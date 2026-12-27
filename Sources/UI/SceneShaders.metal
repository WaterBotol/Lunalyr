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
    float4 state;          // how silent it is (0...1: listened to, and nothing playing), and the same with nobody listening as well; the lead and the low end now
    float4 road, pace;     // how far the road's three streams have run (towards you, away, the street under it), and how fast they go
    float standing[64];    // how far each band stands out from its own last second (`SceneSound.standing`)
    float4 flash;          // the kick for what lights up much of the picture, as in `hits`: never more than three a second
};
typedef constant WLSound &S;
static float bandAt(S s, float x) { x = clamp(x, 0.0, 1.0) * 63.0; int k = int(x); return mix(s.bands[k], s.bands[min(63, k + 1)], x - float(k)); }
/// How far band `x` stands out from its own last second: what to move something large by.
static float stands(S s, float x) { x = clamp(x, 0.0, 1.0) * 63.0; int k = int(x); return mix(s.standing[k], s.standing[min(63, k + 1)], x - float(k)); }
/// The same for all the notes about `x` together, without a corner anywhere along it: for one large soft thing.
static float softStand(S s, float x) {
    x = clamp(x, 0.0, 1.0) * 11.0; int k = int(x); float2 near = 0.0; float f = x - float(k); f = f * f * (3.0 - 2.0 * f);
    for (int i = 0; i < 6; i++) near += float2(s.standing[min(63, k * 5 + i)], s.standing[min(63, (k + 1) * 5 + i)]); return mix(near.x, near.y, f) / 6.0;
}
/// The lead and the low end as one follows them by ear, with the gaps between their notes (`SceneSound.sung`, `.low`).
static float sungNow(S s) { return s.state.z; }
static float lowNow(S s) { return s.state.w; }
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
/// For a screen narrower than `needs` (its width over its height): how much smaller things are drawn there,
/// so that a vertical screen does not cut off what the picture is of. 1 on every ordinary one.
static float snug(U u, float needs) { return min(1.0, u.size.x / u.size.y / needs); }
/// Across the screen, for colours that go from side to side: a very wide one has the same ones, not more.
static float broad(float x, U u) { return x * min(1.0, (16.0 / 9.0) * u.size.y / u.size.x); }
struct Dot { float4 position [[position]]; float size [[point_size]]; float3 ink; float strength; };

#define SCENE(name) fragment half4 name##Background(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]])

/// The tune `ago` seconds back: how high (0...1) and how strong.
static float2 tune(S s, float ago) { float r = clamp(ago * rowRate - s.info.x, 0.0, 157.0); int k = int(r), a = (int(s.info.y) - k + 320) % 160, b = (a + 159) % 160; return mix(s.melody[a], s.melody[b], r - float(k)); }
/// A camera that breathes, and leans in a little on a kick.
static Cam alive(Cam c, U u, S s, float much) { float far = length(c.eye); c.focal *= 1.0 + 0.045 * much * s.kick; c.eye += (c.x * sin(u.flow * 0.21) * 0.030 + c.y * sin(u.flow * 0.27 + 1.0) * 0.020) * far * much; return c; }

/// What the wind carries of a picture, but never from beyond its edge (there it was mirrored, and the grass folded over itself in a
/// strip at the side): the nearer the edge it would come over, the less it goes.
static float2 kept(float2 uv, float2 by) { float2 room = mix(1.0 - uv, uv, step(0.0, by)); return by * smoothstep(0.0, 1.0, room / max(3.5 * abs(by), 1e-5)); }

// ---------------------------------------------------------------- water
// One water for the scenes that have some. (The owner, 27 Dec 2026: "ripples in each layout's ambiance kinda suck". Each had its
// own: rings drawn on it, one for every drum.) It is a surface: sixteen waves from six metres long down to twelve centimetres, most
// of them running towards you and each some other way, every one as fast as water carries that length. So they cross and pass
// through each other and it is never the same twice. What a pixel is too coarse to show is not drawn but told (`fine`), and
// blurs what is mirrored: near by one sees each ripple, far off they lie closer and closer and run together.
struct Water { float2 lean, broad; float fine; };   // how it leans there (across, away from you); the same without the ripples a few points wide; and the square of how much those too small to see lean
constant float4 waterWaves[16] = {   // how many to a metre (across, away), how many a second, where each begins
    float4(-0.005819, -0.1572, 0.4956, 0.56), float4(0.1853, -0.05133, 0.5479, 0.466), float4(0.121, -0.236, 0.6435, 0.587), float4(-0.1251, -0.3398, 0.7519, 0.512),
    float4(0.3692, -0.2451, 0.8318, 0.793), float4(0.08445, -0.6178, 0.9868, 0.303), float4(-0.6392, -0.5029, 1.127, 0.81), float4(0.6834, -0.6928, 1.233, 0.0419),
    float4(-0.3154, -1.179, 1.381, 0.965), float4(1.644, -0.2476, 1.612, 0.616), float4(0.8653, -2.158, 1.907, 0.015), float4(-1.759, -2.273, 2.121, 0.0596),
    float4(3.359, -2.045, 2.484, 0.242), float4(-0.08384, -5.249, 2.874, 0.464), float4(-5.611, -3.174, 3.192, 0.842), float4(4.875, -6.731, 3.639, 0.64) };
/// `at`: where, in metres; `foot`: how much water a pixel covers there, across and away; how steep the long waves are (`swell`) and the short ones (`chop`).
template <int first = 0> static Water water(float2 at, float2 foot, float t, float swell, float chop) {   // `first`: small waters do without the longest
    Water w; w.lean = w.broad = 0.0; w.fine = 0.0;
    for (int k = first; k < 16; k++) {
        float4 v = waterWaves[k]; float steep = mix(swell, chop, smoothstep(2.0, 7.0, float(k))), over = dot(abs(v.xy), foot), keep = exp(-10.0 * over * over); float2 way = v.xy * rsqrt(dot(v.xy, v.xy));
        if (keep > 0.01) { float2 one = way * (steep * keep * cos(6.2831853 * fract(dot(v.xy, at) - v.z * t + v.w))); w.lean += one; w.broad += one * exp(-150.0 * over * over); }
        w.fine += 0.5 * steep * steep * way.y * way.y * (1.0 - keep * keep);
    }
    return w;
}
/// How hard it blows over the water: hardly at all while the music is quiet, and only a full one makes waves.
static float waterWind(S s) { return mix(0.10 + 0.90 * smoothstep(0.45, 1.0, s.info.z), 0.26, s.state.y); }

/// What a drop of rain does to it: a dimple a hand wide, two or three small crests that run out of it unevenly and are gone within a second. `d`: from where it fell, in metres; `h`: its own.
static float2 waterDrop(float2 d, float age, float2 h) {
    float r = length(d) + 1e-4, front = 0.03 + 0.24 * age, wide = 0.026 + 0.018 * age; if (age > 0.95 || abs(r - front) > 2.2 * wide + 0.12 * r) return 0.0;
    float uneven = noise1(d * 13.0 + h * 40.0); float2 way = d / r; r *= 0.88 + 0.24 * uneven; float x = r - front;
    return way * (sin(x * (150.0 - 50.0 * age)) * exp(-x * x / (wide * wide)) * exp(-3.4 * age) * smoothstep(0.95, 0.60, age) * smoothstep(0.0, 0.05, age) * 1.5 * smoothstep(0.30, 0.72, uneven) * (0.5 + 0.7 * h.x));   // (never a whole ring)
}
/// Rain on it that falls all the time, `at` in metres: how it leans there.
static float2 waterRain(float2 at, float2 foot, float t) {
    float2 lean = 0.0; float shows = smoothstep(0.060, 0.012, foot.y); if (shows <= 0.0) return lean;
    for (int k = 0; k < 2; k++) {
        float2 q = at / 0.62 + float2(0.37, 0.61) * float(k), id = floor(q), f = q - id; float own = hash1(id + 17.0 * float(k)), life = 0.8 + 0.7 * own, turn = t / life + own * 9.0; float2 h = hash2(id + 13.7 * fmod(floor(turn), 97.0) + 5.0 * float(k)), edge = min(f, 1.0 - f);
        lean += waterDrop((f - 0.30 - 0.40 * h) * 0.62, fract(turn) * life, h) * smoothstep(0.0, 0.10, min(edge.x, edge.y));
    }
    return lean * 0.075 * shows;
}
/// What a stone does to it. The hole it makes is waves of every length at once, and each length runs at its own pace, the long ones first:
/// so there is no edge to it but a soft front, then crest behind crest, closer and closer, and they lengthen and die away as they go.
/// (`big`: the stone, in metres. After Cauchy and Poisson, for deep water: the wave at `r` is the one that has got there by now.)
static float2 waterStone(float2 d, float age, float big, float own, float foot) {
    float r2 = dot(d, d) + 1e-6, x = 2.4525 * age * age * big / r2; if (x > 6.4 || x < 0.62) return 0.0;
    // No stone is round: its waves are further out on one side and higher on another.
    float r = sqrt(r2); float2 way = d / r; float uneven = sin(way.x * 2.3 + own * 57.0) * sin(way.y * 3.1 + own * 31.0), high = noise1(way * 2.6 + d * 0.9 + own * 91.0); r *= 1.0 + 0.07 * uneven; float k = 2.4525 * age * age / (r * r), x2 = k * big, over = k * 0.159 * foot; x = x2; x2 *= x2;
    return -way * (sin(k * r) * x2 * x2 * exp(-0.25 * x2) * smoothstep(0.62, 1.1, x) * 0.1155 * min(1.0, big / r) * (0.45 + 1.1 * high) * (1.0 - exp(-age * age * 140.0 * big)) * exp(-10.0 * over * over));
}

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
    float3 sung = mix(album(stops, 1.0, 0.92), float3(1.0), 0.35) * sungNow(s) * (0.85 * exp(-dv * dv * 7.0) + 0.25 * exp(-dv * 2.2)) * (0.25 + body);
    inside += 0.75 * lowNow(s) * exp(-pow(length(p - float2(0.0, -0.45)) * 0.9, 2.0) * 1.6);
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
    float3 c = mix(pale * 0.62, album(stops, 0.0, 0.42) * 0.6, smoothstep(0.02, 0.55, p.y)) + mix(pale, float3(1.0), 0.4) * (0.30 + 0.55 * sungNow(s)) * exp(-(7.0 - 2.0 * sungNow(s)) * length(p - float2(0.30, 0.10 + 0.30 * s.pitch)));
    for (int k = 0; k < 7; k++) {
        float n = float(k), near = n / 6.0, t = u.flow * (0.10 + 0.16 * near) + m.drive * 0.12;
        float band = k < 2 ? m.treble : k < 5 ? m.mid : m.bass, high = 0.020 + 0.050 * near + (0.030 + 0.045 * near) * band, k1 = mix(5.2, 1.7, near);
        float crest = 0.13 - 0.105 * n + high * (sin(p.x * k1 + t + n * 2.1) + 0.45 * sin(p.x * k1 * 2.3 - t * 1.4 + n) + 0.20 * sin(p.x * k1 * 5.1 + t * 2.1 + n * 4.0));
        // Each range carries its own octave across the screen, running along it.
        float across = p.x / (u.size.x / u.size.y) + 0.5, part = 1.0 - near, look = clamp(part * 0.82 + 0.16 * (0.5 + 0.5 * sin(across * 6.2831853 * (0.8 + 0.25 * n) + n * 1.9)), 0.0, 1.0); look = clamp(0.04 + 0.78 * across + 0.05 * (n - 3.0) / 3.0, 0.0, 0.86); band = softStand(s, look); crest += (0.024 + 0.135 * near) * band;
        crest += near * near * (0.060 * lowNow(s) * sin(p.x * 1.3 - u.flow * 0.5 + n) + 0.085 * s.kick * exp(-pow((p.x - 0.5 * sin(n * 5.0)) * 1.6, 2.0)));
        // A snare lifts mist off the crests, a hat a glint along them.
        float over = p.y - crest; if (over > 0.0 && over < 0.12) c += pale * s.snare * (0.10 + 0.30 * near) * exp(-over * 38.0) * (0.35 + 1.3 * noise1(float2(p.x * 9.0 + n * 5.0, over * 30.0 - u.flow * 1.5)));
        float d = crest - p.y; if (d < 0.0) continue;
        float3 ink = album(stops, 0.4 + n * 0.62, mix(0.62, 0.26, near)) * mix(0.9, 0.62, near);
        ink = mix(ink, pale * 0.6, 0.55 * (1.0 - near) * (1.0 - near));
        c = mix(c, ink * (0.50 + 0.55 * exp(-d * 13.0) + 0.70 * band * exp(-d * 5.0)) + pale * 0.42 * exp(-d * 95.0) * (0.55 + 0.9 * band + 3.0 * s.hat * pow(noise1(float2(p.x * 26.0 + n * 9.0 - u.time * 3.0, n)), 5.0)), smoothstep(0.0, 0.0022, d));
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
// A ball of dots. Every sound does something of its own to it, and all of
// them all round it: a kick swells the whole ball, the bass pulls it out of
// round, a snare runs over it as a wave, hats throw single dots off it, the
// voice is a hill that climbs and sinks with the tune, and the other notes
// are ripples, low ones broad and high ones fine, each strongest on a side of
// its own.
FRAG(wlPulseGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float r = length(p - float2(0.0, 0.02));
    float3 c = ground(stops, p) + mix(album(stops, 0.0, 0.32), album(stops, 1.0, 0.36), 0.5 + 0.9 * broad(p.x, u)) * 0.17 * exp(-r * r * 3.0) * (0.6 + 0.7 * m.bass);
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
        // (The two broadest are the bass's.)
        float own = k < 2 ? 0.75 * s.bass : crisp(bandAt(s, x)), side = k < 2 ? 1.0 : 0.22 + 0.78 * smoothstep(-0.25, 0.75, dot(d, normalize(float3(cos(a * 1.7 + 1.0), sin(f * 2.3), sin(a * 1.7 + 1.0)))));
        out += own * w * side * (0.26 / (1.0 + 0.40 * f));
    }
    // The voice's hill.
    float3 tip = normalize(float3(0.72 * sin(u.flow * 0.21), mix(-0.85, 0.95, s.pitch), 0.80)); float hill = exp(-(1.0 - dot(d, tip)) * 9.0) * s.vocal; out += 0.36 * hill;
    // The hats' dots.
    float leap = glint(s, hash1(float2(float(n % 997), float(n / 997))), 0.050);
    float ring = 0.0;
    for (int k = 8; k < 14; k++) {
        float4 h = s.hits[k]; if (h.x > 1.9 || h.y <= 0.0) continue;
        float away = acos(clamp(dot(d, aim(h.w, h.z)), -1.0, 1.0)), front = away - h.x * (1.9 + 0.7 * h.z);
        ring += h.y * 0.95 * exp(-front * front * 80.0) * exp(-h.x * 1.5);
    }
    float radius = (0.93 + out) * (1.0 + 0.17 * s.kick) + 0.17 * ring + 0.30 * leap;
    float3 p = d * radius; float fits = snug(u, 0.80); Cam c = look(float3(0.0, 0.25, 4.4), float3(0.0, 0.0, 0.0), 2.0 * fits, u);
    Dot o; o.position = seen(c, p); float facing = dot(d, normalize(c.eye - p)), front = smoothstep(-0.9, 0.7, facing);
    float high = clamp(0.35 + out * 1.6 + 0.30 * ring + 0.5 * leap, 0.0, 1.0);
    // Its colours lie round it like a globe's, and turn with it.
    o.ink = tint(stops, atan2(fixed_.z, fixed_.x) / 6.2831853 + fixed_.y * 0.22 + 0.06 * sin(fixed_.y * 7.0), 0.30 + 0.62 * high + 0.30 * ring) * (0.20 + 0.95 * front * front) * (0.65 + 0.6 * high + 0.7 * ring);
    o.size = fits * tall(u) * (0.0036 + 0.0030 * high + 0.0022 * ring + 0.0020 * leap) * 4.4 / o.position.w * mix(0.65, 1.0, front); o.strength = mix(0.35, 1.0, front);
    return o;
}

// ---------------------------------------------------------------- ripple
// A dark pool set out in dots. A kick is a stone in the middle of it, one broad
// slow ring; a snare a splash, with a crown of drops and a thin quick ring; the
// hats are rain, each drop where it falls and gone; the bass is the swell under
// it all, and the voice a broad rise in the water that goes from side to side
// with the tune. No two alike.
/// `narrow`: how much closer to the middle they fall, on a vertical screen.
static float pool(float2 q, float narrow, S s, Stops stops, thread float &lit, thread float3 &wash) {
    float h = 0.0; lit = 0.0; wash = 0.0;
    for (int k = 0; k < 16; k++) {
        float4 e = s.hits[k]; if (e.x > 4.2 || e.y <= 0.0) continue;
        float2 at = float2((fract(e.w * 17.3 + 0.13) - 0.5) * (e.z < 0.5 ? 3.4 : 6.0) * narrow, -0.4 - (fract(e.w * 7.9) - 0.5) * (e.z < 0.5 ? 2.2 : 3.6));
        float speed = e.z < 0.5 ? 0.95 : 2.1, wide = e.z < 0.5 ? 0.20 : 0.050, high = (e.z < 0.5 ? 0.30 : 0.10) * e.y;
        float r = length(q - at), front = (r - e.x * speed) / wide; if (front > 3.5) continue;
        float fade = exp(-e.x * (e.z < 0.5 ? 0.75 : 2.1)) / sqrt(0.5 + r * 1.4);
        // The crest, and the smaller ones that follow it in.
        float wave = exp(-front * front) + 0.62 * exp(-pow(front + 3.0, 2.0) * 0.8) + 0.34 * exp(-pow(front + 5.8, 2.0) * 0.7) - 0.42 * exp(-pow(front + 1.5, 2.0));
        float glow = max(0.0, wave) * fade * e.y * (e.z < 0.5 ? 1.5 : 1.0); h += wave * high * fade; lit += glow; wash += album(stops, floor(e.w * 5.0) + 0.05, 0.76) * glow;
    }
    return h;
}
FRAG(wlRippleGround, WLSceneVertex) { float2 p = at2(in.position, u); return finish(ground(stops, p) * 0.75 + mix(album(stops, 0.0, 0.34), album(stops, 1.0, 0.34), 0.5 + 0.8 * broad(p.x, u)) * (0.05 + 0.10 * s.pad) * smoothstep(0.0, 0.5, p.y), in.position, u); }
VERT(wlRippleVertex, Dot) {
    const uint across = 250; float2 g = float2(float(n % across), float(n / across));
    // (A vertical screen sees it from further off, and so nearer its feet as well.)
    float fits = snug(u, 0.95), front = 2.0 + 1.0 * (1.0 - fits); float2 q = float2((g.x / 249.0 - 0.5) * 9.6, front - g.y / 169.0 * (front + 4.6));
    float lit; float3 wash; float narrow = snug(u, 1.2), h = pool(q, narrow, s, stops, lit, wash);
    // The bass is a long swell under it all, and the voice a broad rise that goes along with the tune.
    float swell = sin(q.x * 0.9 + q.y * 0.7 - u.flow * 1.1) * (0.085 * s.bass + 0.03 * s.pad); h += swell; lit += max(0.0, swell) * 1.6; 
    // (It was a small bright thing that steered about, and looked like a mouse pointer.)
    float place = 0.0; for (int k = 0; k < 8; k++) place += tune(s, 0.18 * float(k)).x / 8.0;
    float2 sung = (q - float2(mix(-2.6, 2.6, place) * narrow, -0.55)) * float2(0.55, 0.95); float wake = s.vocal * exp(-dot(sung, sung) * 0.95); h += 0.34 * wake; lit += 0.62 * wake;
    // Rain: a dot here and there jumps as a hat falls on it.
    float drop = glint(s, hash1(g * 1.7 + 5.0), 0.012); h += 0.13 * drop; lit += 0.55 * drop;
    // Its splash: a snare throws a crown of drops up.
    float leap = 0.0; for (int k = 8; k < 12; k++) { float4 e = s.hits[k]; if (e.x > 0.75 || e.y <= 0.0) continue; float2 at = float2((fract(e.w * 17.3 + 0.13) - 0.5) * 6.0 * narrow, -0.4 - (fract(e.w * 7.9) - 0.5) * 3.6); float d = abs(length(q - at) - 0.16 - e.x * 0.55); float own = hash1(g + e.w * 31.0); if (d < 0.10 && own > 0.45) leap = max(leap, e.y * own * (e.x * 3.4 - e.x * e.x * 4.6)); }
    h += max(0.0, leap); lit += leap * 1.2;
    Cam c = alive(look(float3(0.0, 1.9, 3.0), float3(0.0, 0.10, -0.65), 1.65 * fits, u), u, s, 0.7); float3 p = float3(q.x, h, q.y);
    Dot o; o.position = seen(c, p); float near = o.position.w, fog = exp(-max(0.0, near - 2.8) * 0.36);
    float up = clamp(lit * 1.1, 0.0, 1.6);
    o.ink = (tint(stops, 0.5 + q.x * 0.085 + q.y * 0.045, 0.46 + 0.36 * min(1.0, up)) * (1.45 + 0.8 * swell) + wash * 1.25 + album(stops, 1.0, 0.86) * wake * 0.45 + album(stops, 4.0, 0.82) * leap * 2.2 + mix(album(stops, 1.0, 0.9), float3(1.0), 0.4) * 0.8 * drop) * fog;
    o.size = fits * tall(u) * 0.0130 * (0.62 + 0.80 * min(1.0, up)) * 1.75 / near; o.strength = smoothstep(4.8, 3.3, abs(q.x)) * smoothstep(-4.6, -3.0, q.y); return o;
}

// ---------------------------------------------------------------- ridges
// The last seconds of sound as country: a new ridge rises in front of you
// with every moment and goes away towards the horizon.
static float3 ridgeSky(float2 p, Stops stops, M m) { float up = p.y - 0.10; return mix(album(stops, 3.0, 0.20) * 0.20, album(stops, 2.0, 0.26) * 0.26, smoothstep(0.55, 0.05, up)) + mix(album(stops, 0.0, 0.46), album(stops, 1.0, 0.50), 0.5 + 0.9 * p.x) * 0.42 * exp(-max(0.0, up) * 7.5) * (0.6 + 0.5 * m.level); }
/// (Centroid: at a crest a pixel's middle can lie past the edge of the land,
/// and what was read out there made the edge specks.)
struct Land { float4 position [[position]]; float row, line [[centroid_perspective]], apart [[centroid_perspective]], over [[centroid_perspective]], deep [[centroid_perspective]], high [[centroid_perspective]], x [[centroid_perspective]]; float3 normal [[centroid_perspective]], sky [[center_no_perspective]]; };
constant int landAcross = 280;
/// The four weights of a cubic B-spline `f` of the way from its second point
/// to its third, and their slopes. What is drawn through one has no corners.
/// (The owner, 26 Dec 2026: "Lines in ridges need to be smoothened out". They
/// were straight from one band to the next, with a corner at each.)
static void ridgeSpline(float f, thread float4 &w, thread float4 &d) { float g = 1.0 - f; w = float4(g * g * g, (3.0 * f - 6.0) * f * f + 4.0, (3.0 * g - 6.0) * g * g + 4.0, f * f * f) / 6.0; d = float4(-g * g, (3.0 * f - 4.0) * f, (4.0 - 3.0 * g) * g, f * f) * 0.5; }
/// Where on the screen a step `t` goes to from `d` away.
static float2 ridgeStep(Cam c, float3 d, float3 t) { float z = -dot(d, c.z); return (float2(dot(t, c.x), dot(t, c.y)) + float2(dot(d, c.x), dot(d, c.y)) * dot(t, c.z) / z) * c.focal / z; }
/// How far from the middle, without a crease down it.
static float ridgeAside(float x) { return sqrt(x * x + 4e-4); }
/// The land `back` rows away: how high, and how steep across and back.
static float3 landAt(S s, float x, float back) {
    float a = ridgeAside(x), r = back - s.info.x, b = (1.02 - 1.04 * a) * 31.5; int k = int(floor(r)); float4 w, d; ridgeSpline(r - floor(r), w, d); float3 v = 0.0;
    // Two splines, through every other band each: as soft as the bed of the sound, and its peaks stay.
    for (int odd = 0; odd < 2; odd++) {
        float at = b - 0.5 * float(odd), whole = floor(at); float4 wb, db; ridgeSpline(at - whole, wb, db); int4 band = clamp(2 * int(whole) + odd + int4(-2, 0, 2, 4), 0, 63);
        for (int j = 0; j < 4; j++) { int ago = k + j - 1; constant float *row = ago < 0 ? s.bands : s.history + (int(s.info.y) - min(ago, 158) + 320) % 160 * 64; float4 heard = float4(row[band.x], row[band.y], row[band.z], row[band.w]); float h = dot(heard, wb); v += 0.5 * float3(h * w[j], dot(heard, db) * w[j], h * d[j]); }
    }
    float t = min(1.0, a / 0.62), e = clamp((a - 0.72) / 0.28, 0.0, 1.0), side = 0.14 + 0.86 * t * t * (3.0 - 2.0 * t), low = 1.0 - 0.45 * e * e * (3.0 - 2.0 * e);
    float high = v.x * v.x * (1.3 - 0.4 * v.x), steep = v.x * (2.6 - 1.2 * v.x), shape = side * low, turn = 0.86 * 6.0 * t * (1.0 - t) / 0.62 * low - 0.45 * 6.0 * e * (1.0 - e) / 0.28 * side;
    return float3(high * shape, (high * turn - steep * v.y * 1.04 * 31.5 * shape) * x / a, steep * v.z * shape);
}
/// The tune `ago` seconds back as one smooth curve: how high, how strong, and
/// how fast it climbs. Three splines, through every third row each: a bend
/// takes a quarter of a second, and the notes keep their heights.
static float3 ridgeTune(S s, float ago) {
    float r = ago * rowRate - s.info.x; float3 v = 0.0;
    for (int part = 0; part < 3; part++) {
        float at = (r - float(part)) / 3.0, whole = floor(at); float4 w, d; ridgeSpline(at - whole, w, d);
        for (int j = 0; j < 4; j++) { int back = 3 * (int(whole) + j - 1) + part; float2 note = back < 0 ? float2(s.pitch, s.vocal) : s.melody[(int(s.info.y) - min(back, 158) + 320) % 160]; v += float3(note * w[j], note.x * d[j] * rowRate / 3.0) / 3.0; }
    }
    return v;
}
FRAG(wlRidgesGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float3 c = ridgeSky(float2(broad(p.x, u), p.y), stops, m) * (0.8 + 0.6 * s.pad);
    // The tune is written across the sky, now at the right.
    float wide = u.size.x / u.size.y, over = p.x - 0.46 * wide, ago = max(0.0, -over / wide * 4.0);
    // (Worked out only near where it runs.)
    if (over < 0.006 && ago < 3.8 && abs(p.y - 0.17 - 0.27 * tune(s, ago).x) < 0.05) {
        float3 note = ridgeTune(s, ago); float slope = note.z * 0.27 * 4.0 / wide, d = length(float2(max(0.0, over), (p.y - 0.17 - 0.27 * note.x) / sqrt(1.0 + slope * slope))), fade = note.y * smoothstep(3.8, 2.0, ago);
        c += (mix(album(stops, 1.0, 0.92), float3(1.0), 0.35) * smoothstep(0.0050, 0.0018, d) * 1.4) * fade;
    }
    return finish(c, in.position, u);
}
VERT(wlRidgesVertex, Land) {
    // `n` is a strip across; the first is the nearest. They stay where they
    // are and the land runs through them: moving, their lines went past
    // thirteen a second, which is a flicker. Near by there are four to a row,
    // then two, then one, and each is as wide as the screen: every step is a
    // few pixels, and every line lies on the edge of a strip.
    float i = float(n + (v & 1)), back = i < 96.0 ? i / 4.0 : i < 168.0 ? i / 2.0 - 24.0 : i - 108.0, seenWide = ((0.80 + 0.068 * back) * u.size.x / u.size.y / 1.45 + 0.10) / (3.0 + back * 0.030);
    float x = (float(v / 2) / float(landAcross) * 2.0 - 1.0) * min(1.0, seenWide), near = clamp(back / 12.0, 0.0, 1.0), rising = 1.25 * (0.35 + 0.65 * near * near * (3.0 - 2.0 * near));
    float3 h = landAt(s, x, back); h = float3(h.xy * rising, h.z * rising + h.x * 1.25 * 0.65 * 6.0 * near * (1.0 - near) / 12.0);
    // A kick runs away down the valley as a step in the ground, the bass heaves the near of it, a snare cracks peaks up at the sides.
    for (int k = 0; k < 5; k++) { float4 e = s.hits[k]; if (e.x > 2.0 || e.y <= 0.0) continue; float d = back - e.x * 2.0 * rowRate, up = 0.20 * e.y * exp(-d * d / 60.0) * exp(-e.x * 0.8) * smoothstep(2.0, 1.6, e.x); h += float3(up, 0.0, -up * d / 30.0); }
    { float up = 0.07 * s.bass * exp(-back * 0.03), heave = up * (1.0 + cos(x * 5.0)); h += float3(heave, -5.0 * up * sin(x * 5.0), -0.03 * heave); }
    for (int k = 8; k < 11; k++) { float4 e = s.hits[k]; if (e.x > 1.5 || e.y <= 0.0) continue; float2 d = float2(x - (fract(e.w * 17.3) < 0.5 ? -1.0 : 1.0) * (0.45 + 0.45 * fract(e.w * 7.9)), back - 14.0 - 60.0 * fract(e.w * 31.0)); float up = 0.55 * e.y * exp(-81.0 * d.x * d.x - 0.01 * d.y * d.y) * smoothstep(0.0, 0.16, e.x) * exp(-e.x * 3.2); h += float3(up, -162.0 * up * d.x, -0.02 * up * d.y); }
    float wide = 3.0 + back * 0.030; float3 p = float3(x * wide, h.x, 2.55 - back * 0.068), side = float3(wide, h.y, 0.0), away = float3(0.030 * x, h.z, -0.068);
    Cam c = alive(look(float3(0.0, 1.10, 3.2), float3(0.0, 0.58, -2.0), 1.45, u), u, s, 0.6); Land o; o.position = seen(c, p); o.row = o.line = back; o.deep = p.z; o.high = h.x; o.x = x; o.normal = normalize(cross(side, away));
    // How many pixels there are from this row to the next, straight across the lines: none on a crest.
    float2 a = ridgeStep(c, p - c.eye, side), b = ridgeStep(c, p - c.eye, away); o.apart = (a.x * b.y - a.y * b.x) / length(a) * 0.5 * tall(u);
    // (Against level ground this far away: nearly edge-on, they go out.)
    o.over = o.apart * o.position.w * o.position.w / (0.0375 * c.focal * tall(u));
    // The sky it fades into: even across the screen, so it is mixed here and not at every pixel.
    o.sky = ridgeSky(float2(broad(o.position.x / o.position.w * 0.5 * u.size.x / u.size.y, u), 0.10), stops, m); return o;
}
FRAG(wlRidgesFragment, Land) {
    // As wide on a slope as on the level, and going out softly over a crest.
    float apart = max(in.apart, 1e-3), row = in.line + clamp(in.row - in.line, -0.7 / apart, 0.7 / apart), line = 1.0 - smoothstep(0.0, 2.1, abs(fract(row / 2.0 + 0.5) - 0.5) * 2.0 * apart);
    line = mix(0.42, line, smoothstep(0.9, 2.9, apart)) * smoothstep(0.06, 0.38, in.over);
    float light = clamp(dot(normalize(in.normal), normalize(float3(-0.4, 0.55, 0.5))), 0.0, 1.0), far = exp(-max(0.0, 0.6 - in.deep) * 0.27);
    float high = clamp(in.high * 1.25, 0.0, 1.0); float hue = 0.04 + 0.86 * (1.0 - ridgeAside(in.x)); float3 c = album(stops, hue * 5.0, 0.30 + 0.20 * high) * (0.08 + 0.26 * light);
    if (line > 0.0) {
        // A hat's glints swell and die away along the line.
        float spot = in.x * 40.0, swell = 0.5 - 0.5 * cos(fract(spot) * 6.2831853); c += tint(stops, hue, 0.34 + 0.62 * high) * line * (0.42 + 0.95 * high + 3.0 * swell * glint(s, hash1(float2(floor(spot), 3.0)), 0.10));
        float ran = 0.0; for (int k = 0; k < 5; k++) { float4 e = s.hits[k]; float d = row - e.x * 2.0 * rowRate; ran += e.y * exp(-d * d / 24.0) * exp(-e.x * 0.8); } c += mix(album(stops, 1.0, 0.92), float3(1.0), 0.4) * line * ran * 1.1;
    }
    return finish(mix(in.sky, c, far), in.position, u);
}

// ---------------------------------------------------------------- blocks
// A land of columns in uneven clumps, with spires here and there, that slowly
// goes by. The owner, 25 Dec 2026: "instead of a billion
// ripples i could see texture and variance in heights based on sound so it
// doesnt look like a sea more like a minecraft basalt biome moving around".
// Every clump belongs to one sound and is moved by no other: the kick's are
// thrown up and settle, the bass's heave, the hats' tick up one column at a
// time, the tune goes from clump to clump as it climbs, and the rest are one
// note of the spectrum each. All of them are everywhere, in every colour.
// Nothing lights up: a column is as bright as its height and the sun make it.
// The colours are the album's, in patches that melt into each other.
// It lies on a very large ball, which leaves one corner of the screen to the
// sky (the owner, 26 Dec 2026: "maybe curve it out so its sitting on a sphere
// that is super large and only leaves one of the corners blankish", and "the
// blocks doesnt need allat texture, just a little pinch is good").
struct Block { float4 position [[position]]; float2 face; bool top [[flat]]; float light [[flat]], own [[flat]]; float2 walls [[flat]]; float3 ink [[flat]]; float4 rims [[flat]]; };
constant int blockWide = 74;   // in each of 62 rows
constant float blockSize = 1.8, ballSize = 165.0, blockLens = 2.3;
/// Where the sun is from any column (east, up, south): each looks the same
/// way solid, and how far it has turned away on the ball is a shade of its own.
constant float3 blockSun = float3(-0.36, 0.92, -0.16);
/// The ball as the camera sees it, which is at 0 and looks along -z: its
/// middle, and three ways out of there: `up` through the middle of the
/// screen, `on` the way the land goes, `side` the axis it turns about.
struct Ball { float3 middle, up, on, side; };
static Ball ball() {
    // (The edge of it goes by 1.04 half screens from the middle, towards the upper right; `wide` is half the angle it fills.)
    float wide = 0.96, turn = 1.082, lean = wide - atan(1.04 / blockLens);
    Ball b; b.middle = -float3(sin(lean) * cos(turn), sin(lean) * sin(turn), cos(lean)) * ballSize / sin(wide);
    float far = -b.middle.z - sqrt(b.middle.z * b.middle.z - dot(b.middle, b.middle) + ballSize * ballSize);
    b.up = (float3(0, 0, -far) - b.middle) / ballSize; float3 down = float3(sin(0.42), -cos(0.42), 0.0);
    b.on = normalize(down - b.up * dot(down, b.up)); b.side = cross(b.up, b.on); return b;
}
/// The patches about `q`: the colour (OKLab) here. Neighbours, corners too,
/// never share one.
static float3 biome(float2 q, Stops stops) {
    q += 9.0 * (float2(noise1(q * 0.055 + 3.0), noise1(q * 0.055 + 47.0)) - 0.5) + 3.0 * (float2(noise1(q * 0.17 + 9.0), noise1(q * 0.17 + 71.0)) - 0.5);
    float2 cell = floor(q / 23.0); float near = 1e3, d[9]; float3 mine[9]; int k = 0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++, k++) {
        float2 c = cell + float2(x, y), at = (c + 0.5 + 0.62 * (hash2(c + 19.0) - 0.5)) * 23.0; int colour = ((int(c.x) + 2 * int(c.y)) % 5 + 5) % 5;
        d[k] = length(q - at); near = min(near, d[k]); mine[k] = stops[colour].xyz;
    }
    float3 sum = 0.0; float all = 0.0, rich = 0.0; for (k = 0; k < 9; k++) { float w = exp(-(d[k] - near) * 0.42); sum += mine[k] * w; rich += length(mine[k].yz) * w; all += w; }
    sum /= all; rich /= all; sum.yz *= clamp(0.85 * rich / max(length(sum.yz), 1e-3), 1.0, 1.8); return sum;
}
/// The clump column `g` stands in: some three to a dozen columns, no two alike.
static float2 clump(float2 g) {
    float2 cell = floor(g / 3.4), best = cell; float near = 1e3;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float2 c = cell + float2(x, y), at = (c + 0.15 + 0.70 * hash2(c + 31.0)) * 3.4; float d = length(g + 0.5 - at) - 0.9 * hash1(c + 77.0); if (d < near) { near = d; best = c; } }
    return best;
}
/// How high the column at `g` stands. Before the music it is all one level
/// floor ("it should still start flat"): the fuller the song, the more
/// uneven the land, and its clump's own sound comes on top.
static float columnHigh(float2 g, S s) {
    float there = 1.0 - s.state.x, awake = there * smoothstep(0.02, 0.60, s.info.z); if (there < 0.002) return 0.0;
    float2 c = clump(g); float own = hash1(g + 3.0), kind = hash1(c * 1.7 + 11.0), which = hash1(c + 53.0);
    float land = 6.4 * noise1(g * 0.085 + 5.0) + 4.0 * (hash1(c + 7.0) - 0.35) + 0.9 * (own - 0.5), spire = own > 0.955 ? 2.0 + 3.0 * which : 0.0;
    land = floor((land + spire - 3.4) * 2.0) * 0.5 * awake;
    float up = 0.0;
    if (kind < 0.17) up = 4.4 * s.kick;
    else if (kind < 0.31) up = 4.9 * s.snare;
    else if (kind < 0.44) up = (own > 0.45 ? 3.2 : 0.7) * s.hat;
    else if (kind < 0.63) up = 4.6 * s.bass;
    else if (kind < 0.78) { float off = (which - s.pitch) / 0.20; up = 6.3 * s.vocal * exp(-off * off); }
    else up = 4.8 * crisp(bandAt(s, 0.12 + 0.80 * which));
    // Within a clump no two rise alike: a few shoot up, some lift a little and
    // some hardly stir, and one in seven goes with another sound altogether.
    float share = hash1(g * 1.31 + 41.0), stray = hash1(g * 0.77 + 91.0);
    if (stray > 0.86) up = stray > 0.95 ? 4.0 * s.bass : 4.0 * crisp(bandAt(s, 0.15 + 0.75 * share));
    return land + up * there * (0.60 + 0.40 * awake) * (0.06 + 1.85 * share * share);
}
VERT(wlBlocksVertex, Block) {
    // The land goes by under the camera; a column keeps what it is for as long as it is there.
    float gone = u.flow * 0.42, whole = floor(gone), step = blockSize / ballSize; int2 cell = int2(int(n) % blockWide - 20, int(n) / blockWide - 36); float2 g = float2(cell) - float2(0.0, whole), slip = float2(0.0, gone - whole);
    // Its own upright, and east and south along the ground there.
    Ball o = ball(); float2 q = (float2(cell) + 0.5 + slip) * step; float3 mid = o.up * cos(q.y) + o.on * sin(q.y);
    float3 up = o.side * sin(q.x) + mid * cos(q.x), east = o.side * cos(q.x) - mid * sin(q.x), south = o.on * cos(q.y) - o.up * sin(q.y);
    // Every screen is a piece of one picture, held by its empty corner: a narrow one shows less of the left, a very wide one less of the foot.
    float shape = u.size.x / u.size.y, fit = max(1.0, shape / 1.85); float2 slide = float2(max(shape, 1.5) - 1.7778 * fit, 1.0 - fit);
    // What is round behind the ball or off the screen is left out before anything more is asked of it.
    Block r; r.position = float4(0, 0, -1, 1); r.face = 0; r.top = false; r.light = 0; r.own = 0; r.walls = 0; r.ink = 0; r.rims = 0;
    float facing = dot(up, -normalize(o.middle)); if (facing < 0.77) return r;
    float3 foot = o.middle + up * (ballSize - 5.0), tip = foot + up * 25.0; float2 a = (foot.xy * blockLens * fit / -foot.z + slide) / float2(shape, 1.0), b = (tip.xy * blockLens * fit / -tip.z + slide) / float2(shape, 1.0);
    if (any(min(a, b) > 1.12) || any(max(a, b) < -1.12)) return r;
    // The land is lower towards the horizon and level beyond it, so its edge stays a curve in a chorus too and nothing comes over it at once.
    float share = smoothstep(0.77, 0.975, facing), h = columnHigh(g, s) * share;
    // Its top, and the two sides that can be seen from here.
    uint face = v / 6, c6 = v % 6; float2 f = float2(c6 == 1 || c6 == 2 || c6 == 4 ? 1.0 : -1.0, c6 == 2 || c6 == 4 || c6 == 5 ? 1.0 : -1.0), by, corner; float3 out, along, over; bool high = face == 0 || f.y > 0.0;
    if (face == 0) { by = float2(-1, 0); corner = f; out = float3(0, 1, 0); along = float3(1, 0, 0); over = float3(0, 0, 1); }
    else if (face == 1) { by = float2(dot(foot, east) > 0.0 ? -1.0 : 1.0, 0.0); corner = float2(by.x, f.x); out = float3(by.x, 0, 0); along = float3(0, 0, 1); over = float3(0, 1, 0); }
    else { by = float2(0.0, dot(foot, south) > 0.0 ? -1.0 : 1.0); corner = float2(f.x, by.y); out = float3(0, 0, by.y); along = float3(1, 0, 0); over = float3(0, 1, 0); }
    // (A corner is worked out as the next column works out its own, so there is no gap between them.)
    float2 k = (float2(cell + int2(corner * 0.5 + 0.5)) + slip) * step; float3 p = o.middle + (o.side * sin(k.x) + (o.up * cos(k.y) + o.on * sin(k.y)) * cos(k.x)) * (ballSize + (high ? h : -5.0));
    // (Seen in a mirror, so that the empty corner is the upper left: the owner, 26 Dec 2026, "flip on Y axis".)
    r.position = float4((slide.x * p.z - p.x * blockLens * fit) / shape, p.y * blockLens * fit - slide.y * p.z, (-p.z - 1.0) * 400.0 / 399.0, -p.z);
    // Across a face -1...1; down a side it goes on from 1 at the top, in half blocks.
    r.face = float2(f.x, high ? f.y : 1.0 - (h + 5.0) / (0.5 * blockSize)); r.top = face == 0;
    r.own = hash1(g + float(face) * 7.0); r.light = max(0.0, dot(out, blockSun)); float2 lean = float2(dot(along, blockSun), dot(over, blockSun)); r.rims = max(0.0, 0.7071 * (dot(out, blockSun) + float4(lean, -lean)));
    // How far what stands west and north of a top is over it, or how far down a side is what stands before it.
    r.walls = (float2(columnHigh(g + by, s), columnHigh(g + float2(0, -1), s)) * share - h) / (0.5 * blockSize);
    r.ink = lit(biome(g * blockSize, stops), 0.42 + 0.020 * clamp(h, -3.0, 9.0)) * mix(0.30, 1.0, smoothstep(0.80, 0.99, facing));
    return r;
}
FRAG(wlBlocksGround, WLSceneVertex) { return finish(ground(stops, at2(in.position, u)) * 0.65, in.position, u); }
FRAG(wlBlocksFragment, Block) {
    // Clean faces with a narrow bevel round them, which takes the light its own way: `edge` is how far off each side is, and how much of the pixel its bevel has.
    float4 edge = float4(1.0 - in.face, 1.0 + in.face), w = max(fwidth(in.face), 1e-4).xyxy, rim = clamp((min(0.07, edge + 0.5 * w) - max(0.0, edge - 0.5 * w)) / w, 0.0, 1.0); float shade;
    if (in.top) { rim.zw *= 1.0 - smoothstep(0.0, 0.17, in.walls); float2 close = 1.0 - 0.60 * smoothstep(0.0, 3.9, in.walls) * exp(-0.9 * edge.zw); shade = close.x * close.y; }   // what stands over it keeps the light off
    else { rim.w = 0.0; shade = mix(0.22, 1.0, smoothstep(-0.45, 5.0, -in.walls.x - edge.y)); }   // darker towards the foot
    // A little stone: no two quite as light, and a grain in two sizes, gone where it is too far off to draw. (Half as much was too clean.)
    float2 stone = in.face * 0.5 + 0.5; float grain = 0.65 * hash1(floor(stone * 8.0) + in.own * 311.0) + 0.35 * hash1(floor(stone * 3.0) + in.own * 173.0) - 0.5;
    shade *= 0.945 + 0.11 * in.own + 0.19 * grain * (1.0 - smoothstep(0.08, 0.25, max(w.x, w.y)));
    float all = rim.x + rim.y + rim.z + rim.w, light = mix(in.light, dot(rim, in.rims) / max(1e-4, all), min(1.0, all));
    return finish(in.ink * (0.195 + 1.03 * light) * shade, in.position, u);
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
    Cam c = alive(look(float3(0.0, 0.0, 4.6), float3(0.0), 2.6 * snug(u, 0.95), u), u, s, 1.0); Bead o; o.position = seen(c, p); o.at = p; o.normal = nrm; o.facing = normalize(c.eye - p); o.high = high; return o;
}
/// Drops a snare shakes off it, that fall back in.
vertex Bead wlFerroDrops(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]]) {
    uint k = n / 12, strip = n % 12; float4 e = s.hits[8 + k % 3]; float2 h = hash2(float2(float(k) + 3.0, floor(e.w * 97.0))); float t = e.x, life = 0.95; float3 way = normalize(float3(h.x * 2.0 - 1.0, h.y * 1.4 - 0.5, 0.35 + fract(h.x * 7.0)));
    float out = 0.72 + 3.1 * t * (0.45 + 0.55 * h.y) * exp(-t * 0.9) - 2.3 * t * t, size = e.y * (0.030 + 0.050 * fract(h.y * 9.0)) * smoothstep(life, 0.55, t) * step(t, life) * smoothstep(0.0, 0.05, t);
    float a = float(v / 2) / 20.0 * 6.2831853, b = float(strip + (v & 1)) / 12.0 * 3.14159265; float3 d = float3(cos(a) * sin(b), cos(b), sin(a) * sin(b)); Cam c = alive(look(float3(0.0, 0.0, 4.6), float3(0.0), 2.6 * snug(u, 0.95), u), u, s, 1.0);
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
// Sheets of cut paper, one on another. Each hollow is opened by a part of the
// sound of its own: the widest by the bass, one that moves up and down by the
// voice and its tune, the rest by the notes between. A kick presses the whole
// stack down at once, a snare lifts the sheets off each other, so that their
// shadows deepen, and the hats catch the light along every cut edge.
static float hollow(float2 p, S s, U u) {
    float h = 0.30 + 0.50 * noise1(p * 1.5 + float2(u.flow * 0.03, 3.0)) + 0.24 * noise1(p * 3.1 - u.flow * 0.04);
    h -= 0.085 * s.kick;
    float2 sung = p - float2(0.42 * sin(u.flow * 0.13), mix(-0.36, 0.38, s.pitch)); h -= 0.62 * s.vocal * exp(-dot(sung, sung) * 26.0);
    for (int k = 0; k < 6; k++) { float f = float(k); float2 o = float2(1.55 * (fract(f * 0.618 + 0.17) - 0.5) + 0.10 * sin(u.flow * 0.11 + f), 0.86 * (fract(f * 0.414 + 0.31) - 0.5) + 0.06 * cos(u.flow * 0.13 + f * 2.0));
        float loud = mix(0.16, 0.74, k == 0 ? s.bass : crisp(bandAt(s, 0.22 + 0.13 * f))); float d = length((p - o) * float2(0.9, 1.1)); h -= (0.10 + 0.62 * loud) * exp(-d * d * (16.0 - 6.0 * loud)); }
    return h;
}
FRAG(wlPaperGround, WLSceneVertex) {
    float2 p = at2(in.position, u); const float sheets = 9.0; float h = hollow(p, s, u) * sheets, level = floor(h), f = h - level; float slope = length(float2(dfdx(h), dfdy(h))) + 1e-4;
    // Shade falls on a sheet from the ones above it, towards the light.
    float shade = 0.0; float2 to = float2(-0.55, 0.83); for (int k = 1; k <= 5; k++) { float reach = float(k) * 0.0075 * (1.0 + 1.7 * s.snare); float above = floor(hollow(p + to * reach, s, u) * sheets) - level; shade = max(shade, clamp(above, 0.0, 1.6) * (1.0 - float(k - 1) / 5.0)); }
    float x = clamp(level / sheets, 0.0, 1.0); float3 ink = ramp(stops, 0.14 + 0.80 * x); float grain = 0.94 + 0.06 * noise1(p * 420.0) + 0.05 * (noise1(p * float2(90.0, 160.0)) - 0.5);
    float rim = smoothstep(2.2, 0.6, f / slope) * (0.22 + 0.85 * s.hat); float3 c = ink * grain * (0.72 - (0.50 + 0.30 * s.snare) * shade * 0.75) + ink * rim; return finish(c, in.position, u);
}

// ---------------------------------------------------------- light trails
// High up between towers at night, looking down on a road (a photograph:
// see THIRD_PARTY_NOTICES). Its windows are the photograph's own, and the city
// waits, softly lit, for the music to switch it on. (The owner, of single towers lit as
// meters: "City still doesnt feel like a visualiser, maybe rework how the
// lights and stuff react".) Each sound is one large movement over all of it:
// the skyline is the spectrum, sixteen bays of floors from the low notes at the
// left to the high ones at the right, up at once and down slowly, with a white
// floor left hanging where each has just been; a kick is a wave of light along
// the road; a snare switches on a scatter of rooms; hats single ones; the tune
// is a light that glides up and down the neon tubes, and a bundle of streaks
// that moves over the lanes. The road is a spectrum too (`traffic`). Every room
// has its own lamp and its own colour, as people have; one in four is dyed by
// patches of the album's that drift over the city, and the walls are dark. (The
// owner, 26 Dec 2026: "the city lights look ai instead of like real rooms with
// lights on in colours", "vibrancy in some areas is good but everywhere makes
// it seem overused", "i dont like how the light sweeps up the building all at once".) The trails on the road are the
// photograph's too, as tangled as they are there, with
// light running through them both ways and a few wild ones across them: more
// of them the fuller the music. (Of clean lanes drawn in their place: "too
// basic and fake feeling i liked the chaotic bit".) There is a breath of fog,
// and it rains a little. With nothing playing it rests, softly lit.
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
/// A colour with less of it in it. (Nearly all that is lit here is lit as a city is, by lamps; the album's own colour is kept
/// for a room here and there, for the streaks and for the kick, or it is everywhere and says nothing.)
static float3 quiet(float3 c, float keep) { return mix(float3(dot(c, float3(0.30, 0.55, 0.15))), c, keep); }
/// How far down the road height `y` is, in widths of it (0 at the bottom).
static float down(float y) { return 3.83 * (1.0 - y) + 0.425 * (1.0 / max(0.030, y - 0.20) - 1.25); }
/// Neon in patches: which of the album's colours is at `p`, moving over the city.
static float3 neon(float2 p, Stops stops, U u, float light, float strong) {
    float w = noise1(p * float2(3.4, 2.6) + float2(u.flow * 0.045, 4.0)) * 0.65 + noise1(p * float2(7.5, 5.0) - float2(3.0, u.flow * 0.060)) * 0.35;
    float3 c = album(stops, w * 9.0 + u.flow * 0.035, light); return mix(c, vivid(c), strong);
}
/// The street lamps along the road (Tools/city-night.swift has taken the photograph's own away).
constant int cityLampCount = 25;
constant float2 cityLamps[cityLampCount] = { float2(0.4277, 0.3067), float2(0.4091, 0.3249), float2(0.3885, 0.3417), float2(0.3663, 0.3600), float2(0.3445, 0.3808), float2(0.3650, 0.4089), float2(0.3538, 0.4308), float2(0.3333, 0.4638), float2(0.3185, 0.4939), float2(0.3014, 0.5274), float2(0.2878, 0.5642), float2(0.2772, 0.6051), float2(0.2720, 0.8500), float2(0.4806, 0.3528), float2(0.4676, 0.3685), float2(0.4299, 0.4369), float2(0.4178, 0.4717), float2(0.4106, 0.5071), float2(0.4007, 0.5787), float2(0.3520, 0.6620), float2(0.4097, 0.6837), float2(0.3607, 0.7780), float2(0.3744, 0.8527), float2(0.3951, 0.9421), float2(0.4907, 0.2595) };
/// Where `CityRoad` lies in the picture.
constant float4 cityRoad = float4(0.19, 0.22, 0.36, 0.78);
/// Light that runs along the road: how much of it is at `across` and `along`
/// now, `way` 1 for what comes and -1 for what goes. Nothing in it keeps step
/// with anything else, as in traffic.
static float running(float across, float along, float way, float t) {
    float a = noise1(float2(across * 17.0 + 3.0, along * 0.50 + way * t * 0.36)), b = noise1(float2(across * 43.0 + 40.0, along * 0.85 + way * t * 0.62)), c = noise1(float2(across * 90.0 + 90.0, along * 1.5 + way * t * 0.95));
    // (Never dark between: they glow, and what moves is a long swell of light.)
    return 0.62 + 1.15 * smoothstep(0.34, 0.96, a) + 0.75 * smoothstep(0.42, 0.98, b) + 0.35 * smoothstep(0.48, 0.98, c);
}
/// The traffic: the trails in the photograph, as tangled as they are (`shot`,
/// its colours there), and some that cut across them. (The owner: "i like the base of the streaks but the
/// streaks dont feel music reactive", and then: "i like it being glowing a lot
/// of the time and not as fast moving and erratic".) They glow, all of the road
/// and all of the time, and long swells of light go slowly along them. The
/// music is in how brightly: across the road lies the spectrum, and each
/// bundle swells and fades with its band, over half a second, and glows
/// the more the stronger it is, and that glow runs on along the road. A kick is a soft wave of light that
/// takes over a second to run the road (`front`); a snare lifts some of them a
/// little; and the tune is one bundle that shines out and moves over the lanes
/// with it.
/// (`far`: how far along its way this is, 0 where it comes on and 1 where it goes off. `level` is what its band was when the light
/// that is here now came on: so light runs on down the road and off the end of it. It used to shine as far as the band was strong
/// now, and drew back whenever that fell. The owner, 26 Dec 2026: "perfect apart from the light shrinking backwards sometimes".)
static float3 traffic(float3 shot, float along, float across, float far, float inside, float px, float level, float front, float wake, Stops stops, U u, S s) {
    bool goes_ = across > 0.37; float full = s.info.z, t = s.road[goes_ ? 1 : 0] * 0.05, rest = max(s.state.x, s.state.y); float3 c = 0.0;
    // White lamps come, red ones go, and what is orange is the road under its street lamps.
    shot *= shot;
    float white = min(shot.r, min(shot.g, shot.b)), red = max(0.0, shot.r - shot.g * 1.35), amber = max(0.0, min(shot.r, shot.g * 1.7) - shot.b * 1.25);
    float lamp = white * (0.35 + 0.65 * white) + 0.55 * red, going = smoothstep(0.30, 0.44, across), run = lamp > 0.004 ? min(2.6, running(across, along, going > 0.5 ? -1.0 : 1.0, t)) : 0.0;
    // How far up the road this bundle shines, brightest at its tip.
    float lit = smoothstep(0.0, 0.42, level) * (1.0 - 0.35 * (goes_ ? far : 1.0 - far));
    float flash = 0.0; for (int k = 0; k < 3; k++) { float4 e = s.hits[8 + k]; if (e.x > 0.9 || e.y <= 0.0) continue; flash += step(0.70, hash1(float2(floor(across * 11.0 + 0.8 * sin(along * 0.9)), floor(along * 0.9 + across * 3.0) + floor(e.w * 91.0)))) * e.y * smoothstep(-0.01, 0.16, e.x) * exp(-e.x * 3.0); }
    float2 note = tune(s, 0.05 + 0.60 * far); float sung = note.y * (1.0 - 0.8 * s.state.x) * exp(-pow((across - (0.10 + 0.80 * note.x)) * 8.0, 2.0));
    float shine = 0.024 + 0.032 * run + (lit * (0.02 + 1.10 * level * level * level) * (0.30 + 0.62 * run) * (1.0 - 0.35 * rest)) * (1.0 - 0.18 * wake) + 1.60 * front * (0.35 + 0.5 * run) + 0.16 * flash + 0.45 * sung;
    float hue = noise1(float2(across * 7.0 + 5.0, along * 0.22 + t * 0.05)); float3 comes = mix(vivid(album(stops, 1.0 + 1.4 * hue, 0.84)), float3(1.0), 0.34), goes = vivid(album(stops, 2.7 + 2.4 * hue, 0.64));
    float hot = 0.22 * min(1.0, front * front + 0.3 * flash); comes = mix(comes, float3(1.0), hot); goes = mix(goes, float3(1.0), 0.6 * hot);
    c += mix(comes, mix(goes, float3(1.0), 0.25 * smoothstep(0.25, 0.9, white)), going) * lamp * shine * 2.0 + goes * red * 0.8 * shine;
    c += mix(album(stops, 3.0, 0.62), album(stops, 1.0, 0.70), 0.4) * amber * (0.07 + 0.12 * s.pad + 0.14 * lit * level + 0.16 * front);
    // The wild ones: they change lanes, cross, swell and thin out, and some flicker. Hardly any in a quiet passage.
    if (inside > 0.0) for (int k = 0; k < 6; k++) {
        float f = float(k), own = hash1(float2(f, 31.0)), other = hash1(float2(f, 57.0)), way = own < 0.45 ? 1.0 : -1.0, z = along + 0.6 * other;
        float lane = mix(0.02, 0.98, fract(own * 7.3)) + 0.085 * sin(z * (0.45 + 0.75 * other) + f * 2.1 + t * 0.05 * way) + 0.022 * sin(z * (1.1 + 0.6 * own) - f - t * 0.08);
        float wide = across - lane; if (abs(wide) > 0.07) continue;
        float at = z * (0.20 + 0.14 * other) + way * t * (0.13 + 0.11 * own) + own * 9.0, cell = floor(at), in_ = fract(at), car = hash1(float2(cell, f + 20.0)); if (way < 0.0) in_ = 1.0 - in_;
        float body = smoothstep(0.96 - 0.70 * full, 1.02 - 0.60 * full, car + 0.10) * smoothstep(0.0, 0.11, in_) * exp(-max(0.0, in_ - 0.09) * (2.4 + 4.0 * other)) * smoothstep(1.0, 0.7, in_) * (0.4 + 1.0 * car); if (body < 0.003) continue;
        float thin = max((0.0015 + 0.0036 * other * other) * (0.5 + 0.9 * noise1(float2(z * 1.8, f))) * (0.45 + 0.55 * smoothstep(0.02, 0.16, in_)), px * 0.70), pair = 0.006 + 0.012 * own;
        float drawn = (exp(-pow((wide - pair) / thin, 2.0)) + 0.8 * exp(-pow((wide + pair) / thin, 2.0))) * min(1.0, 0.0030 / thin + 0.35), head = exp(-pow((in_ - 0.10) * 22.0, 2.0)) * (exp(-pow((wide - pair) / (thin * 1.7), 2.0)) + exp(-pow((wide + pair) / (thin * 1.7), 2.0)));
        float3 ink = way > 0.0 ? mix(vivid(album(stops, 1.0 + own * 2.0, 0.84)), float3(1.0), 0.35) : vivid(album(stops, 2.4 + 3.0 * other, 0.66));
        c += (ink * drawn * body * 1.5 + mix(ink, float3(1.0), 0.6) * head * body * 1.1) * (0.10 + 0.55 * lit * level + 0.35 * front) * inside;
    }
    return c;
}
/// Fog at `q`, `deep` its layer (0 far, 1 near): how thick.
static float fogAt(float2 q, float deep, float t) {
    float2 p = q * mix(3.4, 1.5, deep) + float2(t * mix(0.030, 0.075, deep), t * 0.012 - deep * 7.0); float bend = noise1(p * 0.7 + t * 0.02);
    return smoothstep(0.34, 0.74, layers<3>(p + bend * 0.9));
}
/// The skyline as a spectrum: how tall each of its sixteen bays stands lit, and the floor above it where it has just been.
/// The same all over a bay, so worked out once a frame. (`tune`: how high and how strong the tune is, now and a moment ago.)
struct LitCity { float4 position [[position]]; float4 b0 [[flat]], b1 [[flat]], b2 [[flat]], b3 [[flat]], b4 [[flat]], b5 [[flat]], b6 [[flat]], b7 [[flat]]; float4 t0 [[flat]], t1 [[flat]], t2 [[flat]]; float4 r0 [[flat]], r1 [[flat]], r2 [[flat]], r3 [[flat]], r4 [[flat]], r5 [[flat]], r6 [[flat]], r7 [[flat]], r8 [[flat]], r9 [[flat]]; float beat [[flat]]; };
/// How long light is on the road, from one end to the other.
constant float roadTime = 1.2;
/// How far a band leapt `ago` seconds back: a little for how strong it is, and the most for how much stronger than it has
/// been lately, so that a steady roar does not leave the whole city lit and every hit is a leap.
static float leap(S s, float ago, float x) {
    float v = heard(s, ago, x), usual = 0.25 * (heard(s, ago + 0.22, x) + heard(s, ago + 0.50, x) + heard(s, ago + 0.82, x) + heard(s, ago + 1.18, x));
    return clamp(0.44 * v * v + 1.25 * max(0.0, v - usual + 0.04) * smoothstep(0.05, 0.35, v), 0.0, 1.06);
}
/// Up at once, down slowly (first), and the floor that hangs where it was and then drops (second).
static float2 standing(S s, float x) { float2 v = leap(s, 0.0, x); for (int k = 1; k < 12; k++) { float ago = float(k) * 0.085, was = leap(s, ago, x); v = max(v, float2(was - 1.7 * ago, was - 0.05 - 0.95 * ago * ago)); } return v; }
/// How brightly a bundle of the road's streaks glows, and how far up: its band over the last half second or so, the newest
/// counting most, so that it swells and fades and never jumps. Never out: they glow with nothing in it.
static float reaching(S s, int k, float back) { float x = 0.04 + 0.13 * float(k), v = 0.0, all = 0.0; for (int n = 0; n < 10; n++) { float ago = 0.02 + float(n) * 0.075, w = exp(-ago * 4.6); v += w * leap(s, back + ago, x); all += w; } return clamp(0.10 + 1.35 * v / all, 0.0, 1.10); }
vertex LitCity wlCityVertex(uint v [[vertex_id]], S s [[buffer(3)]]) {
    LitCity o; o.position = float4(v == 1 ? 3.0 : -1.0, v == 2 ? 3.0 : -1.0, 0.0, 1.0);
    #define BAYS(k) float4(standing(s, (float(k) + 0.5) / 16.0), standing(s, (float(k) + 1.5) / 16.0))
    o.b0 = BAYS(0); o.b1 = BAYS(2); o.b2 = BAYS(4); o.b3 = BAYS(6); o.b4 = BAYS(8); o.b5 = BAYS(10); o.b6 = BAYS(12); o.b7 = BAYS(14);
    #undef BAYS
    o.t0 = float4(tune(s, 0.0), tune(s, 0.09)); o.t1 = float4(tune(s, 0.18), tune(s, 0.28)); o.t2 = float4(tune(s, 0.40), tune(s, 0.54)); o.beat = standing(s, 0.05).x;
    // (The road's eight bundles, as they were at five moments of the time it takes to run it.)
    #define LOW(b) float4(reaching(s, 0, b), reaching(s, 1, b), reaching(s, 2, b), reaching(s, 3, b))
    #define HIGH(b) float4(reaching(s, 4, b), reaching(s, 5, b), reaching(s, 6, b), reaching(s, 7, b))
    const float q = roadTime / 4.0; o.r0 = LOW(0.0); o.r1 = HIGH(0.0); o.r2 = LOW(q); o.r3 = HIGH(q); o.r4 = LOW(2.0 * q); o.r5 = HIGH(2.0 * q); o.r6 = LOW(3.0 * q); o.r7 = HIGH(3.0 * q); o.r8 = LOW(4.0 * q); o.r9 = HIGH(4.0 * q);
    #undef LOW
    #undef HIGH
    return o;
}
/// How the two towers on the right stand, as measured on the photograph (Tools/city-night.swift has the same, and has set
/// their rooms by it): the round one ends and the near one begins at `parting`, and each has its own floors.
static float parting(float v) { return 0.660 - 0.036 * (v - 0.5); }
static float roundEdge(float v) { return 0.5245 - 0.007 * smoothstep(0.55, 0.78, v); }
static float nearEdge(float v) { return 0.9065 - 0.036 * (v - 0.5); }
/// Which floor from the top a place is on (whole at the middle of its windows), and how far round the tower (0 its edge, 1
/// facing you): seen from above, its floors dip as they come round.
static float2 roundAt(float2 uv) {
    float d = max(0.0, uv.x - 0.527), v = uv.y - (0.0125 * (1.0 - exp(-d * 100.0)) + 0.125 * d) * (-0.196 + 1.196 * clamp((uv.y - 0.05) / 0.35, 0.0, 1.0)), e = roundEdge(uv.y), f = parting(uv.y) + 0.006;
    return float2((0.0244928 - sqrt(max(0.0, 0.00059990 - 5.52e-5 * (v - 0.0268763)))) / 2.76e-5, acos(clamp((f - uv.x) / (f - e), -1.0, 1.0)) * 0.63662);
}
static float2 flatAt(float2 uv) { float v = uv.y - (0.028155 + 0.109599 * uv.y) * (uv.x - 0.78); return float2((0.036185 - sqrt(max(0.0, 0.00130935 - 2.64e-4 * (v - 0.025988)))) / 1.32e-4, uv.x + 0.0427 * (uv.y - 0.5)); }
/// A place's bay: which of the sixteen, which column of windows, how high in its building this floor is (0 the street, 1 the roof) and how many floors it has.
struct Bay { int n; float column, high, floors, up, turn; };
static Bay bayAt(float2 uv) {
    Bay b; b.turn = 1.0; float foot = 0.955, top = 0.085, pitch, from; int first, last; float wide;
    if (uv.x > roundEdge(uv.y) && uv.x < parting(uv.y)) { float2 r = roundAt(uv); b.n = r.y < 0.39 ? 8 : r.y < 0.69 ? 9 : 10; b.column = 800.0 + floor(r.y * 9.0); b.floors = 39.0; b.up = 1.0 - (r.x + 0.5) / 39.0; b.high = 1.0 - (round(r.x) + 0.5) / 39.0; b.turn = r.y; return b; }
    if (uv.x >= parting(uv.y) && uv.x < nearEdge(uv.y)) { float2 r = flatAt(uv); b.n = r.y < 0.7175 ? 11 : r.y < 0.7730 ? 12 : r.y < 0.8305 ? 13 : 14; b.column = 900.0 + floor((r.y - 0.66) / 0.0290); b.floors = 27.0; b.up = 1.0 - (r.x + 0.5) / 27.0; b.high = 1.0 - (round(r.x) + 0.5) / 27.0; return b; }
    if (uv.x < 0.172) { pitch = 0.0500; wide = 0.0575; from = 0.0; first = 0; last = 2; }
    else if (uv.x < 0.250) { top = 0.150; pitch = 0.0250; wide = 0.0780; from = 0.172; first = last = 3; }
    else if (uv.x < 0.60) { foot = uv.y < 0.47 ? max(0.30, 0.475 - 0.75 * (floor((uv.x - 0.250) / 0.0680) * 0.0680 + 0.039)) : 0.955; top = 0.075; pitch = 0.0200; wide = 0.0680; from = 0.250; first = 4; last = 7; }
    else { top = 0.260; pitch = 0.0300; wide = 0.0850; from = 0.880; first = last = 15; }
    b.n = clamp(first + int(floor((uv.x - from) / wide)), first, last); b.column = floor((uv.x - from) / 0.0290) + from * 100.0;
    b.floors = (foot - top) / pitch; b.up = clamp((foot - uv.y) / (foot - top), -0.05, 1.05); b.high = (floor(b.up * b.floors) + 0.5) / b.floors; return b;
}
fragment half4 wlLightTrails(LitCity in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> photo [[texture(0)]], texture2d<float> windows [[texture(1)]], texture2d<float> trails [[texture(2)]], texture2d<float> walls [[texture(3)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge), whole(filter::nearest, address::clamp_to_edge);
    float full = s.info.z, dot_ = 1.0 / (u.size.y * u.pixelScale.y);
    // The picture fills the screen, and leans in slowly.
    float2 p = at2(in.position, u); float wide = u.size.x / u.size.y, fit = max(wide / cityWide, 1.0), near = 0.945 + 0.022 * sin(u.time * 0.045);
    float2 uv = float2(p.x / cityWide, -p.y) / fit * near + 0.5 + float2(0.007 * sin(u.time * 0.061), 0.018 + 0.007 * cos(u.time * 0.083)), q = float2(uv.x * cityWide, uv.y);
    // It is no flat picture (the owner, 26 Dec 2026: "the non 3d non depth feeling of the city"): the tower on the left and those on
    // the right stand before the road, and that before the far ones. As you sway, what is near passes over what is far, and
    // there is more air before what is further. (Both sides lean in over the street, so that nothing is ever uncovered.)
    const float lean = 0.0062; float sway = lean * sin(u.time * 0.17), rise = 0.0022 * sin(u.time * 0.113 + 1.0);
    float2 left = uv + float2(sway - lean, rise), right = uv + float2(0.62 * (sway + lean), 0.62 * rise); float air, shade = 1.0;
    float depth = smoothstep(0.26, 0.80, uv.y), dl = left.x - 0.2475, dr = roundEdge(right.y) - right.x, de = right.x - nearEdge(right.y);
    if (dl < 0.0) { uv = left; air = 0.0; }
    else if (de > 0.0) { uv += float2(0.08 * sway, 0.0); float e = nearEdge(uv.y); uv.x = e + abs(uv.x - e); air = 0.34; shade = 1.0 - 0.75 * exp(-de * 45.0); }
    else if (dr < 0.0) { uv = right; air = uv.x < parting(uv.y) ? 0.10 : 0.03; }
    else { uv += float2(mix(0.10, 0.40, depth) * sway, mix(0.10, 0.40, depth) * rise); air = mix(0.50, 0.04, smoothstep(0.24, 0.72, uv.y)); shade = (1.0 - 0.55 * exp(-dl * 60.0)) * (1.0 - 0.45 * exp(-dr * 70.0)); }
    float2 seat = uv; float2 step_ = near / fit * dot_ * float2(1.0 / cityWide, 1.0); gradient2d fall(float2(step_.x, 0.0), float2(0.0, step_.y)), fallen(float2(step_.x / cityRoad.z, 0.0), float2(0.0, step_.y / cityRoad.w));
const float3 weigh = float3(0.30, 0.55, 0.15); float3 room = photo.sample(fine, uv, fall).rgb, haze = photo.sample(fine, uv, level(3.0)).rgb; float seen = dot(room, weigh), near_ = dot(photo.sample(fine, uv, level(1.6)).rgb, weigh), soft = dot(haze, weigh), sky = dot(photo.sample(fine, uv, level(6.6)).rgb, weigh); seen *= seen; soft *= soft; near_ *= near_;
    // (What colour its lamp is, however bright.)
    room *= room; room = min(float3(2.4), room / max(1e-4, dot(room, weigh))); haze *= haze; haze = min(float3(2.4), haze / max(1e-4, dot(haze, weigh)));
    // (Their frames and what is in them, crisp.)
    seen = max(0.0, seen + 0.55 * (seen - near_));
    float face = walls.sample(fine, uv, fall).r, around = dot(photo.sample(fine, uv, level(4.6)).rgb, weigh); face *= face; around *= around;
    float window = windows.sample(whole, uv).r, own = hash1(float2(window * 255.0, 3.0));
    // With its lights out.
    float dark = 0.055 * (1.0 - exp(-seen / 0.055)); float3 c = ground(stops, p) * 0.05;
    // The road, and how far this is from it.
    float2 edge = roadAt(clamp(uv.y, 0.268, 1.0)); float span = max(1e-3, edge.y - edge.x), across = (uv.x - edge.x) / span; bool below = uv.y > 0.262;
    float out = below ? max(0.0, max(edge.x - uv.x, uv.x - edge.y)) : length((uv - float2(0.515, 0.268)) * float2(1.0, 0.8)), px = dot_ / (cityWide * span) * near / fit;
    float road = below ? smoothstep(-0.10, 0.0, across) * smoothstep(1.10, 1.0, across) : 0.0;
    // (A kick is the road's, and lights the street: nothing goes up the buildings all at once.)
    Bay b = bayAt(uv); float start = 0.0; for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x < 1.1 && e.y > 0.0) start += e.y * smoothstep(-0.02, 0.03, e.x) * exp(-e.x * 5.0); } start *= 1.0 - 0.75 * max(s.state.x, s.state.y);
    // A snare: a scatter of rooms about one height switch on, others each time.
    float column = 0.0; for (int k = 0; k < 3; k++) { float4 e = s.hits[8 + k]; if (e.x > 1.0 || e.y <= 0.0) continue; float y = 0.20 + 0.60 * fract(e.w * 7.31); column += step(0.55, fract(own * 13.0 + e.w * 9.7)) * e.y * smoothstep(-0.01, 0.03, e.x) * exp(-e.x * 4.0) * exp(-(b.high - y) * (b.high - y) * 22.0); }
    // The skyline is the spectrum, low notes at the left.
    const float4 bays[8] = { in.b0, in.b1, in.b2, in.b3, in.b4, in.b5, in.b6, in.b7 }; float2 stands = (b.n & 1) ? bays[b.n / 2].zw : bays[b.n / 2].xy; 
    // (Nothing playing, or paused: the city rests, some way up every building lit, softly, and hardly moving. The owner, 25 Dec
    // 2026: "keep the streaks and buildings kinda lit up when no song is playing".)
    float rest = max(s.state.x, s.state.y), idle = 0.36 + 0.21 * sin(float(b.n) * 2.3 + 0.7) + 0.05 * sin(u.time * 0.23 + float(b.n) * 1.3); stands = mix(stands, float2(max(0.35 * stands.x, idle), 0.0), rest);
    float half_ = 0.6 / b.floors, lit = smoothstep(-half_, half_, stands.x - b.high), top = smoothstep(1.5 / b.floors, 0.3 / b.floors, abs(stands.y - b.high)) * smoothstep(0.03, 0.14, stands.y);
    float awake = step(mix(0.90, 0.62, rest), fract(own * 5.0)) * (0.26 + 0.08 * sin(u.time * 0.4 + own * 40.0));
    float glow = (1.15 - 0.72 * rest) * lit + 0.9 * top + 1.5 * column;
    // (Colours in patches as large as a building, going over the city: but one room in four only has a lamp of them, the others keep
    // their own and take a little.)
    float3 tone = neon(q * 0.62 + 1.0, stops, u, 0.74, 1.0), hue = min(float3(2.6), tone / max(0.05, dot(tone, weigh))), glass = mix(room, hue, mix(0.20, 0.82, smoothstep(0.72, 0.78, fract(own * 7.31)))); haze = mix(haze, hue, 0.35); tone = quiet(tone, 0.5);
    float light = max(0.0, seen - 0.035), halo = max(0.0, soft - 0.02);
    // (One lit wall among the far ones is no window.)
    light *= 1.0 - 0.85 * smoothstep(0.484, 0.488, uv.x) * smoothstep(0.506, 0.502, uv.x) * smoothstep(0.21, 0.19, uv.y);
    c += glass * light * (0.014 + awake + 1.5 * glow + 2.2 * glint(s, own, 0.12)) * (uv.x > 0.517 && uv.x < 0.925 ? 5.0 : 3.5) * 0.85 + haze * halo * (0.004 + 0.10 * awake + 0.34 * glow) * 0.90;
    // Its walls, floors and balconies, as the photograph has them in its shadows. What lights them: the sky a little, their own
    // windows (`around`), the street from below, and a kick. The round tower turns away from the street's light.
    { float side = b.turn < 1.0 ? 0.30 + 0.95 * pow(max(0.0, cos((b.turn - 0.26) * 1.75)), 1.8) : 0.80, low = exp(-b.up * 2.3), windows_ = max(0.0, around - 0.012) * 9.0 + max(0.0, soft - 0.02) * 2.2;
      float3 cool = quiet(album(stops, 3.0, 0.60), 0.35), street = mix(float3(1.0, 0.68, 0.38), quiet(mix(album(stops, 1.0, 0.70), album(stops, 3.0, 0.62), smoothstep(0.30, 0.60, uv.x)), 0.6), 0.5) * 0.8;
      c += face * (cool * (0.20 + 0.14 * s.pad) * (0.50 + 0.50 * b.up) + street * (0.55 + 0.60 * in.beat + 0.40 * start) * low + haze * 0.7 * windows_ * (0.35 + 0.50 * awake + 2.6 * glow)) * side * (1.0 - road); }
    // (The photograph has a white roof in its top corner, a smear of light with nothing to say: dark.)
    float corner = 1.0 - smoothstep(0.905, 0.925, uv.x) * smoothstep(0.275, 0.225, uv.y); c *= corner * shade;
    // The air before it, lit by the city: thick over what is far.
    { float3 far = quiet(mix(album(stops, 3.0, 0.60), tone, 0.35), 0.55); c = c * (1.0 - 0.72 * air) + far * air * shade * (0.026 + 0.040 * full + 0.026 * in.beat) * (0.40 + 0.9 * smoothstep(0.02, 0.40, uv.y) * smoothstep(1.05, 0.55, uv.y)); }
    // Tubes of neon up the edges of the towers: the tune, a light that glides up and down all of them with it and leaves its way glowing.
    { const float3 tubes[4] = { float3(0.1990, 0.08, 1.0), float3(0.2455, 0.17, 1.0), float3(0.5262, 0.30, 0.95), float3(0.4995, 0.05, 0.20) }; for (int k = 0; k < 4; k++) {
        float3 t = tubes[k]; float2 uv = k < 2 ? left : k == 2 ? right : seat; float d = abs(uv.x - t.x) * cityWide; if (d > 0.10) continue; float ends = smoothstep(t.y, t.y + 0.015, uv.y) * smoothstep(t.z, t.z - 0.015, uv.y), reach = smoothstep(t.y - 0.10, t.y + 0.16, uv.y) * smoothstep(t.z + 0.10, t.z - 0.16, uv.y), h = (t.z - uv.y) / (t.z - t.y), power = 0.05 + 0.06 * full;
        for (int n = 0; n < 6; n++) { float4 two = n < 2 ? in.t0 : n < 4 ? in.t1 : in.t2; float2 note = (n & 1) ? two.zw : two.xy; float o = h - (0.08 + 0.84 * note.x); power += note.y * exp(-o * o * (n == 0 ? 70.0 : 160.0)) * (n == 0 ? 1.5 : 0.62 * exp(-0.45 * float(n))); }
        power = mix(power, 0.30 + 0.05 * sin(u.time * 0.45 + float(k) * 1.9), rest);
        float3 ink = vivid(album(stops, 1.0 + u.flow * 0.05 + uv.y * 0.5, 0.76)); float core = max(0.0011, 0.7 * dot_); c += (mix(ink, float3(1.0), 0.28) * exp(-d * d / (core * core)) * 1.5 * ends + ink * (0.12 * exp(-d * 95.0) + 0.010 * exp(-d * 24.0)) * reach) * power; } }
    // The road, with its traffic.
    { float2 on = (uv - cityRoad.xy) / cityRoad.zw; if (all(on > 0.0) && all(on < 1.0) && dl >= 0.0 && dr >= 0.0) {
        float3 shot = trails.sample(fine, on, fallen).rgb, blur = trails.sample(fine, on, level(3.5)).rgb; c *= 1.0 - 0.85 * smoothstep(0.02, 0.25, max(shot.r, blur.r));
        // (The road that joins it from the left runs the other way about.)
        float joins = smoothstep(0.02, 0.05, edge.x - uv.x) * smoothstep(0.60, 0.54, uv.y + 0.35 * max(0.0, uv.x - 0.30)), a_ = mix(down(clamp(uv.y, 0.262, 1.0)), 2.0 + (uv.x - 0.24) * 16.0, joins), b_ = mix(across, 0.10 + (uv.y + (uv.x - 0.245) * 0.98 - 0.56) * 3.0, joins);
        // (Beside the road there is nothing to light.)
        if (road > 0.0 || max3(shot.r, shot.g, shot.b) + max3(blur.r, blur.g, blur.b) > 0.030) {
        float fade = smoothstep(0.266, 0.300, uv.y), lane = clamp(b_ + 0.035 * sin(a_ * 1.1) + 0.02 * sin(a_ * 2.7 + 1.0), 0.0, 0.999) * 8.0 - 0.5,
            // (How far up the road, square to it, and no two streaks quite alike.)
            turn = 0.16 - 1.05 * exp((0.268 - uv.y) * 3.1), up = (0.925 - uv.y - 2.0 * turn * (uv.x - 0.5 * (edge.x + edge.y)) * (1.0 - joins)) / 0.655 + 0.035 * (noise1(float2(b_ * 26.0, 2.0)) - 0.5);
        // (Eight bundles, their edges as crooked as the lanes.)
        const float4 bundles[10] = { in.r0, in.r1, in.r2, in.r3, in.r4, in.r5, in.r6, in.r7, in.r8, in.r9 }; float far = clamp(b_ > 0.37 ? up : 1.0 - up, 0.0, 1.0), when = far * 4.0; int n = int(max(0.0, lane)), w = min(3, int(when)), n2 = min(7, n + 1); float over = lane < 0.0 ? 0.0 : smoothstep(0.35, 0.65, fract(lane));
        float lit_ = mix(mix(bundles[w * 2 + n / 4][n % 4], bundles[w * 2 + n2 / 4][n2 % 4], over), mix(bundles[w * 2 + 2 + n / 4][n % 4], bundles[w * 2 + 2 + n2 / 4][n2 % 4], over), when - float(w)); lit_ = mix(lit_, 0.80 + 0.09 * sin(b_ * 9.0 + u.time * 0.15), rest);
        // The kick's wave, the length of the road in a second and a quarter.
        float front = 0.0, wake = 0.0; for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 1.6 || e.y <= 0.0) continue; float d = far - (0.86 * e.x - 0.06); front += e.y * smoothstep(0.0, 0.22, e.x) * exp(-e.x * 1.1) * (d > 0.0 ? exp(-d * d * 70.0) : exp(-d * d * 16.0)); wake = max(wake, e.y * smoothstep(-0.15, -0.45, d) * exp(-e.x * 2.4)); } front = 1.0 - exp(-front);
        c += traffic(shot, a_, b_, far, road * fade * (1.0 - joins), px, lit_, front, wake, stops, u, s);
        blur *= blur; c += mix(vivid(album(stops, 1.3, 0.74)), vivid(album(stops, 3.4, 0.62)), smoothstep(0.30, 0.44, across)) * max(blur.r, blur.b) * (0.045 + 0.13 * front + 0.11 * lit_ * lit_); } } }
    // The street lamps: small and warm, a little halo in the damp air and what each throws on the road under it. Always on, and all alike.
    if (dl >= 0.0 && dr >= 0.0 && uv.x > 0.24 && uv.x < 0.53 && uv.y > 0.23) { float lamps = 0.0, core = 0.0;
        for (int k = 0; k < cityLampCount; k++) { float2 d = (uv - cityLamps[k]) * float2(cityWide, 1.0); float size = mix(0.0013, 0.0027, smoothstep(0.28, 0.95, cityLamps[k].y)), r = dot(d, d) / (size * size); if (r > 700.0) continue; core += exp(-r * 0.55); lamps += 0.20 * exp(-r * 0.055) + 0.055 * exp(-sqrt(r) * 0.24); }
        c += float3(1.0, 0.88, 0.70) * core * 1.7 + float3(1.0, 0.56, 0.22) * lamps * (0.9 + 0.25 * full); }
    // The traffic's light on what stands beside it.
    float3 spill = vivid(mix(album(stops, 1.0, 0.70), album(stops, 3.0, 0.62), smoothstep(edge.x, edge.y, uv.x))); c += spill * exp(-out * 22.0) * (1.0 - road) * (0.026 + 0.060 * in.beat + 0.03 * start) * (0.20 + 7.0 * dark + 1.6 * face) * shade;
    // A little fog, down in the street and far off, lit by what is under it.
    { float street = exp(-pow((uv.x - 0.39) * 3.0, 2.0)), thick = 0.42 * fogAt(q, 0.4, u.time) * (0.30 + 0.45 * street * smoothstep(0.95, 0.15, uv.y)) * mix(0.35, 1.0, min(1.0, air * 3.0)); float3 pale = album(stops, 1.0, 0.72), under = mix(tone, float3(dot(pale, float3(0.33))), 0.45) * (0.10 + 1.1 * sky * sky) * (0.12 + 0.75 * full + 0.45 * s.pad) + spill * exp(-out * 6.5) * (0.02 + 0.13 * s.bass);
      c = c * (1.0 - 0.55 * min(1.0, thick)) + under * thick * 0.80 * mix(0.25, 1.0, corner); }
    // A little rain, seen where there is light behind it.
    { float lit_ = clamp(dot(c, float3(0.4)) * 1.6, 0.0, 1.0), drops = 0.0; for (int k = 0; k < 2; k++) { float f = float(k); float2 g = float2(p.x + p.y * 0.10, p.y) * float2(150.0 - 50.0 * f, 5.5 - 1.8 * f); g.y += u.time * (9.0 + 3.0 * f); float line = floor(g.x), h = hash1(float2(line, f + 2.0)); g.y += h * 31.0; float2 in_ = float2(fract(g.x) - 0.5, fract(g.y)); float there = step(0.86, hash1(float2(line, floor(g.y) + 7.0 * f))); drops += there * exp(-in_.x * in_.x * 26.0) * smoothstep(0.0, 0.25, in_.y) * smoothstep(0.75, 0.30, in_.y); } c += (0.008 + 0.11 * lit_) * drops * mix(float3(0.7), tone, 0.5); }
    c *= 1.0 - 0.40 * dot(p, p) / (0.25 * (wide * wide + 1.0)); return finish(c, in.position, u);
}

// ------------------------------------------------------------- jellyfish
// Down in the dark, and made of the song. A kick shuts every bell at once and
// they surge, then open and glide, and the squeeze runs down their threads
// after them. The hem of the big one is now: the whole spectrum runs round it,
// low on the left and high on the right, each canal of the bell lit from the
// hem as high as its part of the sound is loud, and each thread takes what its
// place heard down with it, so the last second and a half of the song hangs in
// the water as light. Two more are the voice, and rise and sink with the tune.
// The bass is the frilled arms in the middle, a snare lights the small ones
// far off, hats glint in the plankton, and chords are the light from above.
// (They swam by themselves, each a little brighter with its instrument, and
// were "not visualiserlike at ALL", the owner, 26 Dec 2026.)
struct Jelly { float4 position [[position]]; float3 normal, facing, ink, heart; float2 on; float who [[flat]], glow; };
struct Swimmer { float3 at, axis; float size, shut; };
/// Furthest first, for they are seen through: fourteen small ones, two, and the big one.
constant int smalls = 14, bigOne = 16;
/// What the kicks have done `ago` seconds back: how far shut a bell is where
/// it closes `late` after its crown, and how far the strokes have carried it.
/// (A stroke has died away before its kick is dropped from the eight, and
/// the squeeze spreads out in the water as it goes.)
static float2 strokes(S s, float ago, float late) {
    float next = smoothstep(0.0, 0.2, s.hits[0].x), quick = 0.15 * (1.0 + 3.0 * ago / (0.6 + ago)); float2 sum = 0.0;
    for (int k = 0; k < 8; k++) { float4 e = s.hits[k]; float a = e.x - ago, b = max(0.0, a - late) / quick; if (a <= 0.0 || e.x > 4.0 || e.y <= 0.0) continue; a /= 0.15;
        sum += e.y * (1.0 - smoothstep(5.0, 8.0, float(k) + next)) * smoothstep(4.0, 2.5, e.x) * float2(2.05 * (1.0 - exp(-1.5 * b * b)) * exp(-0.5 * b), (1.0 - (1.0 + a) * exp(-a)) * exp(-a * 0.24)); }
    // (In a silence the drops that fall for the other scenes are not theirs.)
    sum *= 1.0 - smoothstep(0.0, 0.7, max(s.state.x, s.state.y)); return float2(1.0 - exp(-1.5 * sum.x), sum.y / (1.0 + 0.22 * sum.y));
}
/// How high the tune was and how strong, without the steps of its rows.
static float2 sung(S s, float ago) { float r = ago * rowRate - s.info.x; return r < 0.0 ? mix(float2(s.pitch, s.vocal), s.melody[int(s.info.y) % 160], clamp(r + 1.0, 0.0, 1.0)) : tune(s, ago); }
/// Where jellyfish `i` is `t` into its way round, before its strokes.
static float3 wayOf(int i, float t) {
    float f = float(i), pace = 0.105 + 0.018 * fract(f * 0.618); float3 mid, wide;
    if (i < smalls) { float2 h = fract(f * float2(0.7549, 0.5698) + float2(0.46, 0.46)); mid = float3((h.x - 0.5) * 12.5, (h.y - 0.45) * 5.6, -5.4 + 0.24 * f); wide = float3(0.9, 0.5, 0.2); }
    else if (i == bigOne) { mid = float3(0.25, 0.62, 0.55); wide = float3(0.85, 0.20, 0.15); }
    else { mid = i == 15 ? float3(-2.55, -0.10, -0.5) : float3(2.95, 0.75, -1.5); wide = float3(0.70, 0.55, 0.25); }
    return mid + wide * float3(sin(t * pace + f * 2.4), sin(t * pace * 1.37 + f * 1.1 + 0.6), sin(t * pace * 0.8 + f));
}
static Swimmer swimmer(int i, float ago, float down, U u, S s) {
    float f = float(i), own = fract(f * 0.618), t = u.time * 0.85 - ago; Swimmer w; w.size = i == bigOne ? 1.02 : i == 15 ? 0.60 : i == 14 ? 0.52 : 0.15 + 0.12 * own;
    // Left to themselves they swim slowly, each at its own pace; with the music, together.
    float rate = i < smalls ? 0.34 + 0.16 * own : 0.24 + 0.08 * own, much = 0.16 + 0.60 * max(s.state.y, 0.5 * s.state.x), turn = 6.2831853 * (t * rate + own * 3.0), c = 0.5 + 0.5 * cos(turn - 0.5 * down);
    float at = t + 0.40 * sin(turn - 0.9) / (6.2831853 * rate); w.at = wayOf(i, at); float3 on = wayOf(i, at + 0.6) - w.at; w.axis = normalize(float3(0.0, 0.62, 0.0) + on * float3(2.2, 1.2, 1.2));
    float2 beat = strokes(s, ago + 0.05 * own, 0.05 * down); w.shut = min(1.0, beat.x + much * c * c * c); w.at += w.axis * (0.21 + 0.19 * w.size) * beat.y;
    if (i == 14 || i == 15) { float late = ago + 0.04 + 0.08 * float(i - 14); w.at.y += 0.46 * (sung(s, late).x + sung(s, late + 0.22).x - 1.0); } return w;
}
/// `p`, given for a jellyfish that stands upright, for one that leans.
static float3 leaned(float3 p, float3 axis) { float3 side = normalize(cross(axis, float3(0.0, 0.0, 1.0))), front = cross(side, axis); return side * p.x + axis * p.y + front * p.z; }
static float3 bell(Swimmer w, float a, float down, float t) {
    float hem = down * down, r = sin(min(1.0, down * 1.05) * 1.72) * (1.0 + 0.10 * hem - 0.50 * w.shut * hem) * (1.0 + 0.035 * cos(a * 8.0) * smoothstep(0.6, 1.0, down));
    return float3(cos(a) * r, cos(down * 1.62) * (0.70 + 0.34 * w.shut) - 0.035 * smoothstep(0.8, 1.0, down) * sin(t * 1.4 + a * 2.0), sin(a) * r);
}
/// Which part of the sound is at `a` round the hem: there and back, so it has no seam.
static float placeOf(float a) { return abs(fract(a / 6.2831853) * 2.0 - 1.0); }
static float3 jellyInk(int i, float x, U u, Stops stops) { float f = float(i); return i == bigOne ? album(stops, x * 2.7 + u.time * 0.05, 0.70) : i < smalls ? album(stops, f * 1.7, 0.66) : album(stops, f * 1.9 + x * 1.8 - u.time * 0.04, 0.68); }
/// How brightly part of the sound at `v` shines: against how loud the music
/// is, or in a full passage all of it would, all the time.
static float shine(S s, float v) { float own = clamp(v / (0.42 + 0.68 * s.info.z), 0.0, 1.05); return own * own * own * (0.40 + 0.60 * s.info.z) * (1.0 - 0.70 * s.state.x); }
/// The same, with what stands out of the sound beside it standing out here:
/// round the hem its neighbours, down a thread what came just before and after.
static float keen(S s, float v, float a, float b) { return shine(s, max(0.0, v + 1.3 * (v - 0.5 * (a + b)))); }
/// How brightly the voice shone `ago` seconds back.
static float voiced(S s, float ago) { float v = clamp(sung(s, ago).y / (0.42 + 0.68 * s.info.z), 0.0, 1.0); return v * sqrt(v) * (0.45 + 0.75 * s.info.z) * (1.0 - 0.70 * s.state.x); }
/// How brightly the far ones are lit by the last snares.
static float flash(S s, float own) { float g = 0.0; for (int k = 8; k < 12; k++) { float4 e = s.hits[k]; float a = e.x - 0.08 * own; if (a <= 0.0 || a > 2.0 || e.y <= 0.0) continue; g = max(g, e.y * smoothstep(0.0, 0.10, a) * exp(-a * 3.4)); } return g; }
static float deep(float w) { return exp(-max(0.0, w - 5.0) * 0.20); }
static Cam deepCam(U u, S s) { return look(float3(0.12 * sin(u.time * 0.05), 0.15 + 0.08 * sin(u.time * 0.07), 5.2), float3(0.0), 1.9 * snug(u, 0.90), u); }
FRAG(wlJellyGround, WLSceneVertex) {
    float2 p = at2(in.position, u); float3 c = mix(album(stops, 3.0, 0.18) * 0.16, mix(album(stops, 0.0, 0.34), album(stops, 2.0, 0.34), 0.5 + 0.8 * broad(p.x, u)) * 0.32, smoothstep(-0.55, 0.60, p.y)); float x = p.x + (0.6 - p.y) * 0.24; float rays = smoothstep(0.42, 0.86, layers<3>(float2(x * 2.4 + u.time * 0.012, u.time * 0.03))) * smoothstep(-0.45, 0.6, p.y);
    return finish(c + album(stops, 1.0, 0.72) * rays * (0.04 + 0.30 * s.pad), in.position, u);
}
/// How plainly what is drawn at `on` is seen past the big one: hardly, behind its bell.
static float past(Cam c, float4 on, U u, S s) {
    Swimmer b = swimmer(bigOne, 0.0, 0.7, u, s); float4 q = seen(c, b.at); float2 d = (on.xy / on.w - q.xy / q.w) * float2(c.aspect, 1.0) * q.w / (c.focal * b.size), way = normalize(b.axis.xy); float up = dot(d, way);
    return mix(0.08, 1.0, smoothstep(1.05, 1.15, length(float2((d.x * way.y - d.y * way.x) / (1.05 - 0.25 * b.shut), up / (up > 0.0 ? 0.72 + 0.34 * b.shut : 0.28)))));
}
struct Flake { float4 position [[position]]; float size [[point_size]]; float3 ink; float strength, soft; };
VERT(wlJellyPlankton, Flake) {
    float f = float(n); float2 h = hash2(float2(f, 1.0)), k = hash2(float2(f, 9.0)); float z = -5.0 + 8.2 * k.x; Cam c = deepCam(u, s);
    // Snow in the sea: it hangs there, and sinks a little.
    float3 p = float3((fract(h.x + 0.004 * u.time * (k.y - 0.5)) - 0.5) * 2.0, fract(h.y - 0.0035 * u.time * (0.6 + k.y)) - 0.5, z); float far = 5.2 - z; p.xy *= far * float2(0.56 * c.aspect, 1.16) / snug(u, 0.90); p.xy += 0.03 * float2(sin(u.time * 0.4 + f), cos(u.time * 0.3 + f * 1.7));
    float light = glint(s, k.y, 0.50), px = tall(u) / 1440.0; Flake o; o.position = seen(c, p); o.size = max(1.5, px * (2.4 + 3.6 * h.x * h.x) * 4.6 / max(2.0, far) * (1.0 + 1.8 * light)); o.ink = mix(album(stops, h.y * 5.0, 0.80), float3(1.0), 0.35) * (0.45 + 3.6 * light); o.strength = (0.16 + 0.84 * min(1.0, 1.3 * light)) * deep(far) * smoothstep(2.0, 2.8, far); o.soft = min(0.9, 2.0 / o.size + 0.25); return o;
}
fragment half4 wlJellyPlanktonFragment(Flake in [[stage_in]], float2 at [[point_coord]], U u [[buffer(0)]]) {
    float a = (1.0 - smoothstep(1.0 - in.soft, 1.0, length(at - 0.5) * 2.0)) * in.strength; half4 c = finish(in.ink, in.position, u); return half4(c.rgb * half(a), half(a));
}
VERT(wlJellyVertex, Jelly) {
    int i = n / 20; float strip = float(n % 20), a = float(v / 2) / 56.0 * 6.2831853, down = max(0.001, (strip + float(v & 1)) / 20.0), x = placeOf(a); Swimmer w = swimmer(i, 0.0, down, u, s);
    float3 p = bell(w, a, down, u.time), side = bell(w, a + 0.03, down, u.time) - p, under = bell(w, a, down + 0.02, u.time) - p, nrm = normalize(cross(side, under)); if (dot(nrm, float3(p.x, 0.3, p.z)) < 0.0) nrm = -nrm; nrm = mix(float3(0.0, 1.0, 0.0), nrm, smoothstep(0.0, 0.12, down)); p = leaned(p, w.axis) * w.size + w.at;
    Cam c = deepCam(u, s); Jelly o; o.position = seen(c, p); o.normal = leaned(nrm, w.axis); o.facing = normalize(c.eye - p); o.ink = mix(jellyInk(i, 0.5, u, stops), jellyInk(i, x, u, stops), smoothstep(0.0, 0.55, down)); o.heart = album(stops, float(i) * 1.9 + 1.0, 0.80); o.on = float2(a / 6.2831853, down); o.who = float(i); o.glow = i < smalls ? 0.15 + 2.1 * flash(s, fract(float(i) * 0.618)) : 0.85 + 0.75 * w.shut; if (i != bigOne) o.glow *= past(c, o.position, u, s); return o;
}
FRAG(wlJellyFragment, Jelly) {
    int i = int(in.who); bool small = i < smalls; float down = in.on.y, up = 1.0 - down, many = small ? 14.0 : i == bigOne ? 56.0 : 40.0; float3 nrm = normalize(in.normal); float n = dot(nrm, normalize(in.facing)), rim = pow(1.0 - abs(n), 2.4), near = n > 0.0 ? 1.0 : 0.45;
    // Each canal is one part of the sound, lit from the hem up to how loud it is.
    float g = in.on.x * many + 0.10 * sin(down * 11.0 + floor(in.on.x * many) * 2.0) * up, off = abs(fract(g) - 0.5), x = placeOf((floor(g) + 0.5) / many * 6.2831853), level = small ? 0.4 : i < bigOne ? voiced(s, 0.0) : keen(s, bandAt(s, x), bandAt(s, x - 0.06), bandAt(s, x + 0.06)); float soft = min(0.4, fwidth(in.on.x * many)), line = smoothstep(0.10 + soft, 0.03, off) * smoothstep(0.10, 0.35, down);
    float top = 0.05 + 0.88 * level, lit_ = smoothstep(top, top - 0.20, up) * (0.25 + 0.75 * level), bead = smoothstep(0.34 + soft, 0.10, off) * smoothstep(0.90, 0.97, down);
    // The heart: four horseshoes round the crown.
    float2 q = float2((down - 0.31) * 1.6, (fract(in.on.x * 4.0 + 0.5) - 0.5) * 1.57 * sin(down * 1.7)); float heart = exp(-pow((length(q) - 0.17) * 20.0, 2.0)) * smoothstep(0.15, 0.03, q.x), voice = small || i == bigOne ? 0.0 : voiced(s, 0.0);
    float above = max(0.0, nrm.y) * max(0.0, nrm.y);
    float3 c = in.ink * (0.03 + 0.42 * rim + 0.07 * above * (0.6 + 1.4 * s.pad) + line * (0.05 + 2.4 * lit_) + bead * (0.12 + 2.8 * level) + 0.24 * lit_ * smoothstep(0.5, 0.25, off)) + in.heart * heart * (0.08 + 2.6 * voice); c *= near * in.glow * (small ? 1.7 : 1.0) * deep(in.position.w);
    float al = clamp(0.10 + 0.45 * rim + line * (0.06 + 0.6 * lit_) + bead * (0.1 + 0.6 * level) + heart * 0.5 * voice, 0.0, 0.85) * deep(in.position.w) * near; half4 o = finish(c, in.position, u); return half4(o.rgb, half(al * 0.85));
}
VERT(wlJellyArms, Jelly) {
    // Whose it is, and which: the small ones have seven threads, the two 28 and four arms, the big one 48 and five.
    int i, arm = int(n), count; if (arm < smalls * 7) { i = arm / 7; arm %= 7; count = 7; } else if ((arm -= smalls * 7) < 64) { i = 14 + arm / 32; arm %= 32; count = 28; } else { arm -= 64; i = bigOne; count = 48; }
    bool frill = arm >= count; float f = float(arm), own = hash1(float2(f, float(i))), along = pow(float(v / 2) / 47.0, 1.35), side = float(v & 1) * 2.0 - 1.0, a = frill ? f * 1.2566 + 0.5 : (f + 0.5) / float(count) * 6.2831853, x = placeOf(a), ago = along * (i == bigOne ? 1.5 : i < smalls ? 0.8 : 0.9) * (frill ? 0.7 : 1.0);
    // Each part of one is where the hem was that long ago, let down by the water.
    Swimmer was = swimmer(i, ago, 1.0, u, s); float3 top = frill ? float3(cos(a) * 0.13, 0.22, sin(a) * 0.13) : bell(was, a, 0.98, u.time - ago); top.xz *= 1.0 - (frill ? 0.0 : 0.42) * along; float t = u.time * 0.8;
    float reach = along * (frill ? 1.35 + 0.35 * own : 2.0 + 0.9 * own); float3 hang = normalize(-was.axis + float3(0.0, -0.8, 0.0)), sway = along * float3(0.13 * sin(t * 0.9 - along * 4.4 + f * 0.7) + 0.05 * sin(t * 1.7 - along * 9.0 + f * 2.1), 0.0, 0.10 * cos(t * 0.8 - along * 4.0 + f * 1.3));
    float3 p = was.at + (leaned(top, was.axis) + hang * reach + sway) * was.size; Cam c = deepCam(u, s); float far = max(0.5, -dot(p - c.eye, c.z));
    float heard_ = heard(s, ago, frill ? 0.13 : x), light = i < smalls ? 0.10 + 1.2 * flash(s, fract(float(i) * 0.618) + along * 3.0) : frill ? shine(s, heard_) * (0.25 + 0.75 * s.bass) : i < bigOne ? voiced(s, ago) : keen(s, heard_, heard(s, ago + 0.22, x), heard(s, max(0.0, ago - 0.22), x));
    float broad = frill ? was.size * 0.115 * (1.0 - 0.75 * along) * smoothstep(0.0, 0.12, along + 0.03) * (1.0 + 0.45 * s.bass) : max(was.size * 0.0046 * (1.0 - 0.5 * along) * (1.0 + 2.0 * light), 0.75 * far / (0.95 * tall(u)));
    p += normalize(float3(-hang.y, hang.x, 0.0)) * side * broad;
    Jelly o; o.position = seen(c, p); o.normal = float3(0, 0, 1); o.facing = float3(f, frill ? 1.0 : 0.0, u.time); o.ink = frill ? album(stops, float(i) * 1.9 + 2.4, 0.66) : jellyInk(i, x, u, stops); o.heart = 0.0; o.on = float2(side, along); o.who = float(i); o.glow = light; if (i != bigOne) o.ink *= past(c, o.position, u, s); return o;
}
FRAG(wlJellyArmsFragment, Jelly) {
    float across = in.on.x, along = in.on.y, al, much;
    if (in.facing.y > 0.5) {
        // Lace: its edges are ruffled, and it is pleated across.
        float f = in.facing.x * 7.0, wave = noise1(float2(along * 26.0 - in.facing.z * 0.25, f + (across > 0.0 ? 3.0 : 0.0))), edge = 0.42 + 0.58 * wave, pleat = noise1(float2(along * 58.0 + across * 5.0, f + across * 2.0 - in.facing.z * 0.2)), body = smoothstep(edge, edge - 0.16, abs(across));
        al = body * (0.22 + 0.45 * pleat + 0.45 * smoothstep(edge - 0.34, edge - 0.08, abs(across))) * smoothstep(0.0, 0.10, along) * (1.0 - along) * (1.0 + 0.6 * along) * (0.65 + 1.1 * in.glow); much = 0.36 + 2.2 * in.glow;
    } else { al = (1.0 - across * across) * (1.0 - along * along) * (0.16 + 1.5 * in.glow); much = 0.26 + 3.2 * in.glow; }
    float far = deep(in.position.w); half4 o = finish(in.ink * much * far, in.position, u); al = clamp(al * far, 0.0, 0.92); return half4(o.rgb * half(al), half(al * 0.8));
}

// ----------------------------------------------------------------- flock
// Starlings at dusk, tens of thousands of them. A
// murmuration is a sheet that folds: where it is seen edge on it is dark, and
// waves of birds closing up run through it. Here a kick sends such a wave from
// its head to its tail, a snare parts it in two for a moment, the bass opens
// it out, the voice takes it up and down with the tune, the hats make it
// shiver, and along its length its edge is the spectrum.
struct Bird { float4 at, way; };
static Cam flockEye(U u) { return look(float3(0.0, -0.20, 4.4), float3(0.0, 0.10, 0.0), 2.20 * snug(u, 1.15), u); }
constant uint birds = 38000;
static float3 airflow(float3 p, float t) { return float3(noise1(p.yz * 0.9 + float2(t, 3.0)) - noise1(p.zy * 0.9 + float2(5.0, -t)), noise1(p.zx * 0.9 + float2(-t, 11.0)) - noise1(p.xz * 0.9 + float2(2.0, t)), noise1(p.xy * 0.9 + float2(t, 17.0)) - noise1(p.yx * 0.9 + float2(-t, 7.0))); }
kernel void wlFlockStep(device Bird *all [[buffer(0)]], constant Plate &plate [[buffer(1)]], S s [[buffer(3)]], uint n [[thread_position_in_grid]]) {
    if (n >= birds) return; Bird b = all[n]; float2 h = hash2(float2(float(n % 991), float(n / 991))), k = hash2(h * 91.0 + 3.0); float t = s.info.w;
    // Its place in the sheet: how far along it (-1 the head, 1 the tail), and how far across.
    float x = 2.0 * h.x - 1.0; x = x * (0.72 + 0.28 * abs(x)) * (0.70 + 0.42 * hash1(h * 53.0 + 9.0)); float side = (h.y + k.y - 1.0), thin = (k.x - 0.5) * (0.05 + 0.10 * fract(h.y * 7.0)), lag = (x + 1.0) * 0.42, tt = t - lag;
    for (int j = 0; j < 4; j++) { float4 e = s.hits[j]; if (e.x > 1.6 || e.y <= 0.0) continue; float d = x - (-1.15 + e.x * 1.75); x -= 0.62 * e.y * d * exp(-d * d * 26.0) * exp(-e.x * 0.5); }
    float part = crisp(bandAt(s, 0.06 + 0.88 * abs(x))), wide = (0.20 + 0.34 * part + 0.16 * s.bass) * pow(max(0.02, 1.0 - 0.80 * x * x), 0.8) * (1.0 + 0.35 * sin(x * 3.1 + t * 0.27));
    float2 across = turn2(float2(side * wide * 1.25, thin), 1.35 * sin(x * 1.7 + tt * 0.40) + 0.7 * sin(tt * 0.23));
    float3 place = float3(x * (1.45 + 0.22 * s.bass), across.x + 0.24 * sin(x * 2.3 + tt * 0.52) + 0.09 * sin(x * 5.2 - tt * 0.85), across.y + 0.42 * sin(x * 1.8 - tt * 0.36));
    for (int j = 0; j < 3; j++) { float4 f = s.hits[8 + j]; if (f.x < 1.1 && f.y > 0.0) place.y += (side + 0.16 * (hash1(h * 37.0 + 5.0) - 0.5) + 0.10 * sin(x * 9.0 + 2.0 * float(j) + t * 0.3) > 0.0 ? 1.0 : -1.0) * f.y * 1.30 * f.x * exp(-f.x * 3.6) * (0.12 + 0.55 * abs(side) + 0.45 * hash1(h * 71.0 + 1.0)) * (0.45 + 0.55 * sin(x * 2.2 + 1.3 * float(j) + 1.2)); }
    place.xz = turn2(place.xz, 0.55 * sin(t * 0.17)); place.xy = turn2(place.xy, 0.30 * sin(t * 0.21 + 1.0)); place += airflow(place * 2.0 + float3(0, 0, t * 0.12), t * 0.24) * 0.17;
    float2 note = tune(s, lag * 0.6); float3 to = float3(0.42 * sin(tt * 0.31), 0.55 + mix(-0.26, 0.40, note.x) * (0.25 + 0.75 * note.y) + 0.08 * sin(tt * 0.47), 0.0);
    if (b.way.w < 0.5) { b.at = float4(to + place, k.y); b.way = float4(0.6, 0.0, 0.2, 1.0); }
    float3 d = to + place - b.at.xyz; float3 v = b.way.xyz + (d * 30.0 - b.way.xyz * 7.4 + (float3(k, h.y) - 0.5) * s.hat * 34.0) * plate.step; float speed = length(v); v *= min(speed, 4.2) / max(speed, 1e-3); b.way.xyz = v; b.at.xyz += v * plate.step; b.at.w += plate.step * (6.0 + 5.0 * k.x + 9.0 * s.hat); all[n] = b;
}
/// The evening they fly in: a photograph of a lake after sunset, parted into
/// its sky and what stands before it (Tools/lake-evening.swift), so that
/// nothing in it is still. The album colours its light. The water is made here:
/// it mirrors sky, trees and birds through its own ripples, and each band of
/// the spectrum shivers its own stretch of it. Trees and reeds move in the
/// wind, which freshens with the bass; mist drifts along the shore, thin cloud
/// goes over, and fireflies wink in the reeds with the hats.
constant float lakeWide = 1.5, lakeBank = 0.5835, lakeShore = 0.6020;   // the photograph's shape, its bank's top and the water's edge
/// How far up its middle lies in the photograph, `big` times its least size: what a wide screen loses it loses mostly at
/// the foot, and past 16 to 9 from both ends alike, so that the water's edge stays where it is and some lake is left.
static float lakeUp(float big) { return min(0.20 * (1.0 - 1.0 / big), 0.157926 / big - (lakeShore - 0.5)); }
/// Where in the photograph a place on screen is: it fills the screen.
static float2 lakeAt(float2 p, float wide) { float big = max(1.0, wide / lakeWide); float2 uv = 0.5 + float2(p.x / lakeWide, -p.y) / big; uv.y -= lakeUp(big); return uv; }
/// How many times too fine the picture is for the screen, in steps of half (given outright: worked out from
/// neighbouring dots, it goes wrong along the shore, where they look at far places).
static float lakeStep(texture2d<float> of, U u) { float wide = u.size.x / u.size.y; return max(0.0, log2(float(of.get_width()) / (u.size.x * u.pixelScale.x * max(1.0, lakeWide / wide)))); }
static float lakeEdge(float wide) { float big = max(1.0, wide / lakeWide); return (0.5 - lakeUp(big) - lakeShore) * big; }
/// The colours that are one and the same all over the picture, worked out once a frame.
struct LakeInk { float4 position [[position]]; float3 cloudCool [[flat]], cloudWarm [[flat]], glow [[flat]], hazeCool [[flat]], hazeWarm [[flat]], dark [[flat]], glint [[flat]], paleCool [[flat]], paleWarm [[flat]]; };
static float3 calmer(float3 c, float much) { return mix(float3(dot(c, float3(0.33))), c, much); }
vertex LakeInk wlFlockLakeVertex(uint v [[vertex_id]], Stops stops [[buffer(1)]]) {
    LakeInk o; o.position = float4(v == 1 ? 3.0 : -1.0, v == 2 ? 3.0 : -1.0, 0.0, 1.0);
    o.cloudCool = album(stops, 2.0, 0.40) * 0.36; o.cloudWarm = album(stops, 1.0, 0.88) * 0.36; o.glow = album(stops, 1.0, 0.80); o.hazeCool = calmer(album(stops, 2.0, 0.50) * 0.80, 0.60); o.hazeWarm = calmer(album(stops, 1.0, 0.72) * 0.80, 0.60);
    o.dark = album(stops, 3.0, 0.14) * 0.26; o.glint = mix(album(stops, 1.0, 0.86), float3(1.0), 0.25) * 0.30; o.paleCool = calmer(album(stops, 2.0, 0.58) * 0.82, 0.58); o.paleWarm = calmer(album(stops, 1.0, 0.80) * 0.82, 0.58); return o;
}
/// Only the foot of the picture, where the reeds stand.
vertex LakeInk wlFlockReedsVertex(uint v [[vertex_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]]) {
    float wide = u.size.x / u.size.y, big = max(1.0, wide / lakeWide), top = 2.0 * (0.5 - lakeUp(big) - 0.755) * big; const float2 at[6] = { float2(-1, 0), float2(1, 0), float2(-1, 1), float2(1, 0), float2(1, 1), float2(-1, 1) };
    LakeInk o; o.position = float4(at[v].x, mix(-1.0, top, at[v].y), 0.0, 1.0); o.dark = album(stops, 3.0, 0.13) * 0.26; o.glow = mix(album(stops, 1.0, 0.90), float3(1.0, 0.86, 0.50), 0.65) * 0.85; o.cloudCool = o.cloudWarm = o.hazeCool = o.hazeWarm = o.glint = o.paleCool = o.paleWarm = 0.0; return o;
}
/// The photograph's light in the album's colours: cool above, warm where the sun went down.
static float3 lakeLight(float3 shot, constant float4 *stops) {
    float lum = dot(shot, float3(0.30, 0.59, 0.11)), warm = smoothstep(-0.10, 0.34, shot.r - shot.b), mid = smoothstep(-0.26, 0.02, shot.r - shot.b), l = clamp(0.03 + 1.00 * pow(max(lum, 1e-3), 0.72), 0.0, 0.92);
    float3 c = mix(album(stops, 2.0, l * 0.94), album(stops, 0.0, l), mid); c = mix(c, album(stops, 1.0, min(0.94, l * 1.14)), warm) * smoothstep(0.02, 0.20, lum);
    // (No sky is as strong as a record cover.)
    return mix(float3(dot(c, float3(0.30, 0.59, 0.11))), c, 0.46 + 0.26 * warm);
}
/// Everything above the water, at a place in the photograph. `soft` blurs it, in steps of half the size.
static float3 lakeSky(float2 uv, float soft, float breeze, LakeInk ink, texture2d<float> sky, texture2d<float> shapes, constant float4 *stops, U u, S s) {
    constexpr sampler fine(address::clamp_to_edge, filter::linear, mip_filter::linear);
    float3 c = lakeLight(sky.sample(fine, float2(uv.x, min(uv.y, lakeBank - 0.001) / lakeBank), level(lakeStep(sky, u) + soft * 0.5)).rgb, stops);
    float up = lakeBank - uv.y, glow = exp(-pow(uv.x * 1.35, 2.0) - pow((uv.y - 0.50) * 4.2, 2.0));
    // Thin cloud goes over, lit from below on the side of the sun.
    float thick = smoothstep(0.09, 0.26, up) * smoothstep(0.66, 0.36, up);
    if (soft > 0.0) thick *= 0.35;   // (In the water a cloud is no more than a dimness.)
    else if (thick > 0.01) thick *= smoothstep(0.48, 0.80, layers<3>(float2(uv.x * 1.7 - u.flow * 0.020 + 0.7 * uv.y, uv.y * 9.0 + 1.5 * noise1(float2(uv.x * 2.0 - u.flow * 0.012, 4.0)))));
    c = mix(c, c * 0.62 + mix(ink.cloudCool, ink.cloudWarm, smoothstep(0.75, 0.0, uv.x + 0.4 * up)), 0.60 * thick);
    c += ink.glow * glow * (0.06 + 0.16 * s.pad + 0.10 * s.info.z);
    if (uv.y < 0.355) return c;   // (Nothing stands as high as this.)
    // The trees: each part of them the more in the wind the higher it is.
    float high = clamp(up / 0.20, 0.0, 1.2), gust = sin(u.time * 0.83 + uv.x * 7.0) + 0.7 * sin(u.time * 1.37 + uv.x * 19.0) + (soft > 0.0 ? 0.0 : 1.2 * (noise1(float2(uv.x * 34.0 + u.time * 0.9, uv.y * 30.0)) - 0.5));
    float stands = shapes.sample(fine, uv + float2(0.0011 * breeze * gust * high * high, 0.0004 * breeze * gust * high), level(lakeStep(shapes, u) + soft)).r;
    float mist = exp(-max(0.0, up) * 34.0) * (0.30 + 0.70 * noise1(float2(uv.x * 5.0 - u.flow * 0.10, u.flow * 0.03)));
    float3 haze = mix(ink.hazeCool, ink.hazeWarm, smoothstep(0.75, 0.05, uv.x));
    c = mix(c, haze, 0.36 * mist); return mix(c, mix(ink.dark, haze, 0.03 + 0.26 * mist * smoothstep(-0.017, 0.006, up)), stands);
}
/// What stands nearest, the reeds and the grass: how much of it is at a place.
static float lakeReeds(float2 uv, float breeze, texture2d<float> shapes, U u) {
    if (uv.y < 0.755) return 0.0; constexpr sampler fine(address::clamp_to_edge, filter::linear, mip_filter::linear);
    // (The geese on the right are in no wind.)
    float high = clamp((0.945 - uv.y) / 0.19, 0.0, 1.1), loose = 1.0 - 0.93 * smoothstep(0.825, 0.865, uv.x), way = sin(u.time * 1.05 + uv.x * 11.0) + 0.6 * sin(u.time * 1.9 + uv.x * 47.0) + 1.0 * (noise1(float2(uv.x * 60.0, u.time * 0.7)) - 0.5) + 0.8;
    return shapes.sample(fine, uv + float2(-0.0034 * breeze * way * high * high * loose, 0.0), level(lakeStep(shapes, u))).r;
}
fragment half4 wlFlockGround(LakeInk in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> sky [[texture(0)]], texture2d<float> shapes [[texture(1)]]) {
    float2 p = at2(in.position, u); float wide = u.size.x / u.size.y; float2 uv = lakeAt(p, wide); float breeze = 1.0 + 1.3 * s.bass; float3 c;
    float deep = uv.y - lakeShore, x = uv.x;
    if (deep < 0.0) c = lakeSky(uv, 0.0, breeze, in, sky, shapes, stops, u, s);
    else {
        float band = crisp(bandAt(s, 0.04 + 0.92 * x)), far = 0.010 / (deep + 0.014);
        float2 wave = float2(x * (5.0 + 40.0 * far), log(deep + 0.022) * 24.0); float rip = noise1(wave + float2(u.flow * 0.10, u.flow * 0.8)) - 0.5 + 0.6 * (noise1(wave * 2.3 + float2(-u.flow * 0.13, u.flow * 1.2)) - 0.5);
        float shake = (0.40 + 1.5 * band + 0.6 * s.bass) * smoothstep(0.0, 0.03, deep); float2 back = float2(x + 0.0050 * rip * shake, lakeShore - 0.017 - deep * 1.02 - 0.040 * rip * shake * (0.25 + 5.0 * deep));
        c = lakeSky(float2(back.x, min(back.y, lakeShore - 0.017)), 1.2 + 9.0 * deep, breeze, in, sky, shapes, stops, u, s) * (0.90 - 0.95 * deep) * (1.0 + 0.50 * rip * shake);
        c += in.glint * band * smoothstep(0.10, 0.40, rip) * smoothstep(0.0, 0.03, deep) * smoothstep(1.15, 0.25, x);
        // The bank's own dark foot, and mist over the water in long slow banks.
        c *= mix(0.30, 1.0, smoothstep(0.0, 0.012, deep));
    }
    float low = exp(-pow((uv.y - 0.628) * 15.0, 2.0)) + 0.35 * exp(-pow((uv.y - 0.74) * 13.0, 2.0));
    if (low > 0.01) { float drift = layers<3>(float2(x * 3.2 - u.flow * 0.055, uv.y * 16.0 + u.flow * 0.02)), thick = low * smoothstep(0.36, 0.78, drift) * mix(0.62, 0.34, s.info.z);
      c = mix(c, mix(in.paleCool, in.paleWarm, smoothstep(0.8, 0.05, x)), thick); }
    return finish(c * (1.0 - 0.12 * dot(p, p)), in.position, u);
}
/// The birds in the water: every third one, upside down, broken by the ripples.
struct LakeWing { float4 position [[position]]; float dark; };
vertex LakeWing wlFlockMirrorVertex(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]], const device Bird *all [[buffer(4)]]) {
    // (Each a short stroke across, where its own ripple throws it.)
    Bird b = all[n * 3]; LakeWing o; o.position = seen(flockEye(u), b.at.xyz); float wide = u.size.x / u.size.y, edge = 2.0 * lakeEdge(wide), x = o.position.x / o.position.w, y = o.position.y / o.position.w, down = edge - 0.74 * (y - edge), own = hash1(float2(float(n), 5.0));
    float rip = noise1(float2(x * 5.0 + own, down * 46.0 - u.flow * 1.6)) - 0.5, near = clamp((edge - down) / 0.8, 0.0, 1.0); down += (0.030 + 0.035 * near) * rip * (1.0 + 1.4 * s.bass) + 0.018 * (own - 0.5); x += 0.010 * rip;
    const float2 corner[6] = { float2(-1, 0), float2(0, 1), float2(1, 0), float2(-1, 0), float2(1, 0), float2(0, -1) }; float2 at = corner[v] * float2((0.0046 + 0.0040 * near) / wide * 1.6, 0.0013 + 0.0011 * near);
    o.position = float4(x + at.x, down + at.y, 0.5, 1.0); o.dark = (0.32 - 0.14 * near) * step(0.0, y - edge); return o;
}
fragment half4 wlFlockMirrorFragment(LakeWing in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> shapes [[texture(1)]]) {
    float2 uv = lakeAt(at2(in.position, u), u.size.x / u.size.y); if (uv.y < lakeShore + 0.008) discard_fragment();
    half4 c = finish(album(stops, 3.0, 0.14) * 0.22, in.position, u); return half4(c.rgb * half(in.dark), half(in.dark));
}
/// The reeds over it all, and the fireflies among them.
fragment half4 wlFlockReeds(LakeInk in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> shapes [[texture(1)]]) {
    float2 p = at2(in.position, u), uv = lakeAt(p, u.size.x / u.size.y); if (uv.y < 0.755) discard_fragment();
    float there = lakeReeds(uv, 1.0 + 1.6 * s.bass, shapes, u); float3 c = in.dark, lamps = float3(0.0);
    float px = 1.0 / u.size.y; if (uv.y > 0.755) for (int k = 0; k < 11; k++) { float f = float(k); float2 h = hash2(float2(f, 7.0)); float t = u.time * (0.05 + 0.05 * h.x) + f; float2 at = float2(0.04 + 0.80 * h.x + 0.030 * sin(t * 2.1) + 0.012 * sin(t * 5.3), 0.80 + 0.075 * h.y + 0.018 * sin(t * 3.0 + f)), d = (uv - at) * float2(lakeWide, 1.0);
        float r = dot(d, d); if (r > 0.0006) continue; float beat = fract(u.time * (0.11 + 0.07 * h.y) + h.x * 9.0), wink = smoothstep(0.0, 0.05, beat) * smoothstep(0.34, 0.08, beat) + 0.9 * glint(s, h.x, 0.30), core = max(0.0011, 1.0 * px); lamps += in.glow * wink * (exp(-r / (core * core)) + 0.10 * exp(-r / (core * core * 26.0))); }
    half4 o = finish(c, in.position, u); float3 l = min(lamps, 1.0); return half4(o.rgb * half(there) + half3(l), half(there));
}
struct Wing { float4 position [[position]]; float dark; };
vertex Wing wlFlockVertex(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]], const device Bird *all [[buffer(4)]]) {
    Bird b = all[n]; float3 way = normalize(b.way.xyz + float3(0.05, 0.0, 0.0)), side = normalize(cross(way, float3(0, 1, 0))), up = cross(side, way); float flap = 0.55 * sin(b.at.w * 3.0), size = 0.0070 + 0.0038 * hash1(float2(float(n), 2.0)); uint k = v % 3; float w = v < 3 ? 1.0 : -1.0; float3 p = b.at.xyz + (k == 0 ? way * size * 0.9 : k == 1 ? -way * size * 0.6 : side * w * size * 1.55 + up * flap * size * 1.4 - way * size * 0.3);
    Cam c = flockEye(u); Wing o; o.position = seen(c, p); o.dark = clamp(1.25 - (o.position.w - 2.6) * 0.22, 0.35, 1.0); return o;
}
FRAG(wlFlockFragment, Wing) { half4 c = finish(album(stops, 3.0, 0.14) * 0.22, in.position, u); return half4(c.rgb * half(in.dark), half(in.dark)); }

// ================================================== Wet Window
// A town at night through a window in the rain, from one photograph parted in
// two (Tools/wet-window.swift): the drops on the glass, which stay, and what is
// behind them, which moves by itself: it sways, cars go by out of focus, and
// every light is a sound of its own that goes up and down with it, half of
// them in the album's colours. A snare shakes a drop loose, which runs down
// and leaves the glass clear behind it for a while; hats glint in the others.

/// The part of the glass on the screen: it fills it.
static float2 wetAt(float2 p, U u) { float wide = u.size.x / u.size.y, fit = max(wide / (16.0 / 9.0), 1.0); return float2(p.x * (9.0 / 16.0), -p.y) * 0.915 / fit + 0.5; }
/// Where the town is behind it: as from a seat by the window, never quite still.
static float2 townAt(float2 uv, U u, S s) {
    float t = u.time; float2 sway = float2(0.026 * sin(t * 0.13) + 0.012 * sin(t * 0.31 + 1.0), 0.011 * sin(t * 0.19 + 2.0) + 0.005 * sin(t * 0.43));
    return (uv - 0.5) * (0.985 - 0.012 * s.bass) + 0.5 + sway;
}
/// How bright a light is, 0 to 1 and over. The strongest and a few more are the kick's, some are the
/// snare's, one in nine follows the voice, and the rest share the spectrum out.
static float wetLight(float id, S s) {
    float k = fract(id * 0.61803399 + 0.13), x = 0.04 + 0.92 * k;
    if (id < 1.5 || (int(id) % 9) == 4) return 0.10 + s.kick;
    if ((int(id) % 9) == 7) return 0.08 + s.snare;
    if ((int(id) % 9) == 2) return s.vocal;
    // Up as its sound comes in over what there was of it, and down again as that stays.
    float now = bandAt(s, x), bed = 0.5 * (heard(s, 0.20, x) + heard(s, 0.45, x));
    return 0.42 * crisp(now) + 2.6 * max(0.0, now - 0.94 * bed);
}
/// What the lights do to a place: how bright it is, and how much of the album's colour is on it.
struct WetGain { float much, level; float3 dye; float dyed; };
static WetGain wetGain(float2 uv, U u, Stops stops, S s, texture2d<float> lamps) {
    constexpr sampler near(filter::nearest, address::clamp_to_edge); float2 one = 1.0 / float2(lamps.get_width(), lamps.get_height()); WetGain g = { 0.0, 0.0, float3(0.0), 0.0 };
    // (What lies on the wet street keeps its own colour.)
    float last = -1.0, level = 0.0;
    for (int k = 0; k < 4; k++) {
        float3 l = lamps.sample(near, uv + (float2(k & 1, k >> 1) - 0.5) * one * 1.4).rgb; float id = floor(l.x * 255.0 + 0.5); if (id < 0.5) continue;
        // With nothing playing each comes and goes slowly, in its own time.
        if (id != last) { last = id; float own = fract(id * 0.7548777); level = mix(0.15 + 1.85 * wetLight(id, s), 0.62 + 0.50 * sin(u.time * (0.22 + 0.30 * own) + own * 40.0), s.state.y); level = mix(0.55 + 0.30 * min(level, 1.4), level, l.z); }
        g.much += 0.25 * l.y; g.level += 0.25 * l.y * level;
        float dyed = (int(id) % 2) == 1 ? 0.0 : 0.80 * smoothstep(0.76, 0.68, uv.y); g.dyed += 0.25 * l.y * dyed; g.dye += 0.25 * l.y * dyed * album(stops, id * 0.77 + 0.3, 0.70);
    }
    return g;
}
static float3 wetLit(float3 c, WetGain g) {
    float light = max(c.x, max(c.y, c.z)); float3 own = g.much > 0.001 ? c * (g.level / g.much) : c, dye = g.dyed > 0.001 ? light * 1.7 * g.dye / g.dyed * (g.level / g.much) : own;
    // (Its colour reaches further out than its light: no ring of the old one is left about it.)
    float colour = g.much > 0.001 ? g.dyed / g.much : 0.0; float3 haze = g.dyed > 0.001 ? mix(c, light * g.dye / g.dyed, colour * smoothstep(0.0, 0.25, g.much)) : c;
    // (The glow about a light goes down with it: left as it was it stood round a dim one as a ring.)
    float glow = mix(0.70, g.much > 0.001 ? clamp(g.level / g.much, 0.10, 0.70) : 0.70, smoothstep(0.0, 0.10, g.much));
    return mix(haze * glow, mix(own, dye, colour), g.much);
}
static float3 wetPhoto(texture2d<float> t, float2 uv, float soft) { constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge); return pow(t.sample(fine, uv, level(soft)).rgb, float3(2.2)); }
/// Cars along the street, out of focus as all of it is, seen from the side: a white or amber lamp at
/// the front and a red one behind, the nearer lane going right, the next left. They go as the road
/// in the city does, so the music drives them and they never stop; a kick is in the headlamps, and a
/// snare in the brakes. No two are alike: cars, vans and bicycles, each at its own pace, height, size,
/// sharpness and strength. Their lights run together in pairs, the film of water on the glass bends each
/// one differently from place to place, and what stands in the street hides them now and then.
static float3 wetCars(float2 uv, U u, Stops stops, S s) {
    float3 out = 0.0; float2 p = float2(uv.x * (16.0 / 9.0), uv.y);
    if (uv.y < 0.54 || uv.y > 0.99) return out;
    // The water on the glass, the same for all that passes behind it.
    float2 bend = float2(noise1(p * float2(17.0, 13.0) + 3.0), noise1(p * float2(15.0, 16.0) + 41.0)) - 0.5, fine = float2(noise1(p * 31.0 + 7.0), noise1(p * 29.0 + 23.0)) - 0.5;
    for (int i = 0; i < 15; i++) {
        float f = float(i), h = hash1(float2(f, 3.0)), k = hash1(float2(f, 9.0)), m = hash1(float2(f, 17.0)), q = hash1(float2(f, 29.0)), v = hash1(float2(f, 47.0)); int lane = i % 3;
        bool bike = q < 0.18, van = q > 0.74; float way = lane == 1 ? -1.0 : 1.0, far_ = lane == 0 ? 1.0 : lane == 1 ? 0.74 : 0.50;
        float gone = fract(h + f * 0.381 + s.road[lane == 1 ? 1 : 0] * 0.0062 * mix(0.66, 1.28, m) * mix(0.72, 1.0, far_) * (bike ? 0.55 : 1.0)), x = (way < 0.0 ? 1.0 - gone : gone) * 2.7 - 0.46;
        float size = 0.0195 * mix(0.55, 1.0, far_) * mix(0.72, 1.45, k * k) * (bike ? 0.55 : van ? 1.15 : 1.0), y = (lane == 0 ? 0.668 : lane == 1 ? 0.628 : 0.600) + 0.020 * (v - 0.5) * far_ - (van ? 0.010 : 0.0) + 0.0012 * sin(gone * 90.0 + f);
        float half_ = size * (bike ? 2.2 : van ? mix(5.0, 7.0, v) : mix(2.7, 4.6, v)); if (abs(p.x - x) > half_ + size * 6.0) continue;
        // Posts, people, a parked van: some of the way along each lane there is something in front.
        float hidden = mix(0.10, 1.0, smoothstep(0.20, 0.52, noise1(float2(p.x * 6.5 + p.y * 1.7 + float(lane) * 31.0, 5.0 + p.y * 4.0))));
        for (int end = 0; end < 2; end++) {
            bool front = end == 0; float e = hash1(float2(f, front ? 61.0 : 71.0)), r = size * (front ? mix(0.85, 1.25, e) : mix(0.55, 0.95, e)), dx = p.x - (x + way * (front ? half_ : -half_)); if (abs(dx) > r * 5.5) continue;
            float under = p.y - (y + size * (front ? 0.0 : mix(-0.5, 0.3, v)));
            float2 at = float2(dx, under) / r + (bend * 0.75 + fine * 0.42) * min(1.0, r / 0.014); at = float2(at.x + at.y * (e - 0.5) * 0.5, at.y) / float2(mix(0.94, 1.18, m), mix(0.92, 1.12, e));
            // The lamp on this side of the car and the one beyond it, run together.
            float one = length(at), two = length(at - float2(way * mix(0.25, 1.05, v), -0.10 - 0.35 * e)) / mix(0.62, 0.92, k), blend = saturate(0.5 + 0.5 * (two - one) / 0.45), d = bike ? one : mix(two, one, blend) - 0.45 * blend * (1.0 - blend);
            float3 own = front ? (q < 0.45 ? float3(1.0, 0.86, 0.62) : k > 0.72 ? float3(1.0, 0.58, 0.18) : float3(0.88, 0.94, 1.0)) : mix(float3(1.0, 0.05, 0.03), float3(1.0, 0.17, 0.04), v); if (front && i % 4 == 1) own = mix(own, album(stops, f * 0.9, 0.74) * 1.4, 0.6);
            float light = (front ? mix(0.42 + 0.90 * s.kick, 0.60, s.state.y) : mix(0.30 + 1.25 * s.snare, 0.42, s.state.y)) * mix(0.55, 1.45, front ? m : e) * mix(0.75, 1.0, far_), soft = mix(0.16, 0.62, front ? v : k);
            float disc = smoothstep(1.0 + soft, 1.0 - soft, d) * (0.56 + 0.26 * min(1.0, d * d)) * (0.88 + 0.24 * noise1(p * 40.0 + f)), glow = 0.13 * exp(-d * 1.1) * smoothstep(3.4, 1.2, d);
            float wave = under > 0.0 ? r * 8.0 * under * (noise1(float2(p.y * 70.0 + f * 9.0, u.time * 1.6)) - 0.5) : 0.0, ahead = front ? 0.15 * smoothstep(0.0, 1.5, way * dx / r) * exp(-max(0.0, way * dx / r) * 0.75) * exp(-pow(under / r - 0.7, 2.0) * 1.1) : 0.0;
            float back = under > 0.0 ? 0.30 * exp(-pow((abs(dx) + wave) / (r * (1.0 + 4.0 * under)), 2.0)) * smoothstep(0.02, 0.06, under) * exp(-under * mix(11.0, 20.0, e)) * (0.35 + 1.1 * noise1(float2(p.y * 46.0 + f * 5.0, u.time * 0.9))) : 0.0;
            out += own * light * ((disc + glow + ahead) * hidden + back * (0.4 + 0.6 * hidden));
            // A van has a small amber lamp up on its roof line.
            if (van && front) { float t = length((float2(dx + way * r * 1.2, under + size * 2.6) / (r * 0.42)) + bend * 1.2); out += float3(1.0, 0.52, 0.12) * 0.26 * light * smoothstep(1.35, 0.65, t) * hidden; }
        }
    }
    return out;
}
static float3 wetTown(float2 uv, U u, Stops stops, S s, texture2d<float> behind, texture2d<float> lamps) {
    float3 b = wetPhoto(behind, uv, 0.0); float3 c = wetLit(b, wetGain(uv, u, stops, s, lamps));
    // The haze over the street breathes with the bass.
    c += b * smoothstep(0.55, 1.0, uv.y) * 0.60 * s.bass; return c + wetCars(uv, u, stops, s);
}
#define WET(name, In) fragment half4 name(In in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> glass [[texture(0)]], texture2d<float> behind [[texture(1)]], texture2d<float> lamps [[texture(2)]])
WET(wlWetGround, WLSceneVertex) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 uv = wetAt(at2(in.position, u), u), there = townAt(uv, u, s); float3 c = wetTown(there, u, stops, s, behind, lamps);
    // What a drop does to it: less of it, or a glint of all the lights there are.
    float drop = (glass.sample(fine, uv).r - 0.502) * 2.0; c *= clamp(1.0 + 1.9 * min(0.0, drop + 0.02), 0.0, 1.0);
    float bright = max(0.0, drop - 0.03); if (bright > 0.0) {
        float own = hash1(floor(uv * float2(150.0, 84.0))); float3 near = wetPhoto(behind, there, 5.0), tone = mix(float3(1.0), album(stops, own * 5.0, 0.86), 0.45);
        c += pow(bright, 1.7) * tone * (0.50 + 0.35 * s.info.z + 3.4 * glint(s, own, 0.25) + 2.0 * dot(near, float3(0.33)));
    }
    return finish(c * 1.55, in.position, u);
}

/// A drop that runs. `at`: x, y, size, its own number; `way`: speed, where its
/// run began, how long until it starts, and 1 while it runs, up to 2 as its
/// track mists over again.
struct Run { float4 at, way; };
constant uint wetRuns = 48;
/// It wanders down the glass the same way however it is asked.
static float wetPath(float x, float y, float own) { return x + 0.026 * (noise1(float2(y * 5.0, own * 90.0)) - 0.5) + 0.008 * (noise1(float2(y * 19.0, own * 50.0 + 7.0)) - 0.5); }
kernel void wlWetStep(device Run *all [[buffer(0)]], constant Plate &plate [[buffer(1)]], S s [[buffer(3)]], uint n [[thread_position_in_grid]]) {
    if (n >= wetRuns) return; Run w = all[n]; float f = float(n), h = hash1(float2(f, 1.0)), dt = plate.step, lively = 0.55 + 0.9 * s.info.z;
    if (w.way.w < 0.5) { w.at = float4(0.0, -9.0, 0.0, h); w.way = float4(0.0, 0.0, 0.5 + h * 9.0, 1.0); }
    if (w.at.y < -8.0) {
        // Waiting: until its time comes, or a snare shakes it loose.
        w.way.z -= dt * lively; for (int j = 8; j < 11; j++) { float4 e = s.hits[j]; if (plate.first > 0.5 && e.x < 0.02 && e.y > 0.0 && fract(e.w * 7.0 + h) < 0.16) w.way.z = 0.0; }
        if (w.way.z <= 0.0) { float r = hash1(float2(f, float(plate.tick % 9973))), q = fract(r * 71.0), big = fract(r * 31.0); w.at = float4((r - 0.5) * 1.9, -0.05 + 0.58 * q, 0.0046 + 0.0085 * big * big, fract(r * 13.0)); w.way = float4(0.0, w.at.y, 0.0, 1.0); }
    } else if (w.at.y < -0.60) { w.way.w += dt / 4.5; if (w.way.w >= 2.0) { w.at.y = -9.0; w.way.z = 1.0 + 9.0 * fract(w.at.w * 19.0); w.way.w = 1.0; } }
    else {
        // It sticks, gathers, and slides on.
        float slip = smoothstep(0.38, 0.72, noise1(float2(w.at.y * 7.0, w.at.w * 40.0))), to = (0.025 + 0.60 * slip) * (0.55 + 70.0 * w.at.z) * lively;
        w.way.x += (to - w.way.x) * min(1.0, dt * (to > w.way.x ? 3.0 : 9.0)); w.at.y -= w.way.x * dt; w.at.z = max(0.0042, w.at.z - 0.0035 * w.way.x * dt);
    }
    all[n] = w;
}
struct WetOut { float4 position [[position]]; float2 q, p; float size [[flat]], run [[flat]], there [[flat]]; };
static float4 onGlass(float2 p, U u) { return float4(p.x * 2.0 * u.size.y / u.size.x, p.y * 2.0, 0.0, 1.0); }
/// The clear way behind each.
vertex WetOut wlWetTrack(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], const device Run *all [[buffer(4)]]) {
    Run w = all[n]; WetOut o; uint row = v / 2; float side = v % 2 ? 1.0 : -1.0, t = float(row) / 40.0, up = min(0.80, w.way.y - w.at.y), y = w.at.y + up * t, wide = w.at.z * 0.92 * (1.0 - 0.45 * t);
    o.p = float2(wetPath(w.at.x, y, w.at.w) + side * wide * 1.3, y); o.q = float2(side * 1.3, t); o.position = w.at.y < -8.0 ? float4(-9, -9, 0, 1) : onGlass(o.p, u); o.size = w.at.z; o.run = 1.0; o.there = 2.0 - w.way.w; return o;
}
WET(wlWetTrackFragment, WetOut) {
    float a = smoothstep(1.0, 0.50, abs(in.q.x)) * smoothstep(1.0, 0.20, in.q.y) * 0.94 * smoothstep(0.0, 0.8, in.there); if (a < 0.01) discard_fragment();
    half4 c = finish(wetTown(townAt(wetAt(in.p, u), u, s), u, stops, s, behind, lamps) * 1.55, in.position, u); return half4(c.rgb * half(a), half(a));
}
vertex WetOut wlWetDrop(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], const device Run *all [[buffer(4)]]) {
    const float2 corner[6] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(-1, 1), float2(1, -1), float2(1, 1) }; Run w = all[n]; WetOut o; float2 q = corner[v] * 1.2; float high = 1.10 + min(0.55, w.way.x * 1.5); if (q.y > 0.0) q.y *= high;
    o.p = float2(wetPath(w.at.x, w.at.y, w.at.w), w.at.y); o.q = q; o.position = w.at.y < -0.60 ? float4(-9, -9, 0, 1) : onGlass(o.p + q * w.at.z, u); o.size = w.at.z; o.run = high; o.there = smoothstep(0.0, 0.02, w.way.y - w.at.y); return o;
}
/// Each is a small lens: the town stands on its head in it, wide and dark at
/// the rim, as in the drops of the photograph.
WET(wlWetDropFragment, WetOut) {
    float2 q = in.q; if (q.y > 0.0) q.y /= in.run; q.x *= 1.0 + 0.40 * max(0.0, q.y); float d = length(q), px = 1.0 / (in.size * u.size.y * u.pixelScale.y), cover = smoothstep(1.0 + px, 1.0 - px, d) * in.there; if (cover < 0.01) discard_fragment(); d = min(d, 1.0);
    float2 here = townAt(wetAt(in.p, u), u, s); float3 back = wetPhoto(behind, here - q * float2(0.016, -0.028) * d, 1.0), all = wetPhoto(behind, float2(mix(0.5, here.x, 0.5), 0.42), 6.0) + 0.012, turned = wetPhoto(behind, float2(here.x, 0.5) - q * float2(0.10, -0.40), 3.5);
    float3 c = back * 0.55 + turned * 0.45; float rim = smoothstep(0.62, 1.0, d); c *= 1.0 - 0.62 * rim * (0.45 + 0.55 * smoothstep(-0.4, 0.8, q.y));
    c += all * (3.4 * smoothstep(0.50, 0.78, d) * smoothstep(1.0, 0.84, d) * smoothstep(0.20, 0.95, -q.y) + 8.0 * smoothstep(0.26, 0.04, length(q - float2(-0.26, 0.42))));
    half4 o = finish(c * 1.55, in.position, u); return half4(o.rgb * half(cover), half(cover));
}

// ----------------------------------------------------------- fluted glass
// Coloured light behind a pane of fluted glass. Every flute is a lens, and
// stands in front of a sound of its own: the light behind it climbs as high
// as that sound is loud, and what it was a moment ago stands behind it.
static float3 fluteLight(float2 q, float wide, U u, Stops stops, S s) {
    float3 c = mix(album(stops, 3.0, 0.20) * 0.34, album(stops, 2.0, 0.28) * 0.34, smoothstep(-0.5, 0.5, q.y + 0.25 * sin(q.x * 1.3 + u.flow * 0.05)));
    // Low notes in the middle, high ones out at both sides, all of it drifting.
    float place = 0.5 - 0.46 * cos(6.2831853 * ((q.x / wide + 0.5) * 0.75 + u.flow * 0.0035));
    for (int k = 3; k >= 0; k--) {
        float f = float(k), v = heard(s, f * 0.42, place) + 0.16 * s.kick * smoothstep(0.55, 0.05, place) * (1.0 - 0.25 * f), top = -0.40 + 0.16 * f + (0.58 - 0.05 * f) * v + 0.07 * sin(q.x * (1.7 + f) + u.flow * 0.13 + f * 2.0);
        float d = top - q.y, in_ = smoothstep(-0.05 - 0.05 * f, 0.07, d);
        float3 ink = tint(stops, 0.11 + 0.23 * f + 0.16 * q.x + u.flow * 0.004, (0.36 + 0.46 * v) * (1.0 - 0.10 * f)) * (0.48 + 0.95 * exp(-max(d, 0.0) * 2.4)); ink = max(0.0, mix(float3(dot(ink, float3(0.21, 0.72, 0.07))), ink, 1.34));
        c = mix(c, ink, in_ * (0.94 - 0.10 * f));
    }
    return c;
}
SCENE(wlFlutedGlass) {
    float2 p = at2(in.position, u); float wide = u.size.x / u.size.y, n = 30.0, w = wide / n;
    float at = p.x / w, own = floor(at) + 0.5, f = at - own;                       // -0.5...0.5 across a flute
    // Each flute is a round lens: it shows a stretch of the room several flutes wide, squeezed and the
    // other way round, so an edge behind it breaks into steps; steeper towards its sides.
    float nx = f * 1.86, steep = nx / sqrt(max(0.06, 1.0 - nx * nx)), bend = 2.3 + 1.5 * s.kick, x = own * w - w * bend * steep * 0.72;
    float2 q = float2(x, p.y + 0.012 * steep); float soft = w * 0.16;
    float3 c = 0.5 * fluteLight(q, wide, u, stops, s) + 0.25 * fluteLight(q + float2(soft, 0.012), wide, u, stops, s) + 0.25 * fluteLight(q - float2(soft, 0.012), wide, u, stops, s);
    // The glass itself: darker where it turns away, a dark join, and the window's light along one shoulder.
    float px = fwidth(at), join = smoothstep(0.5, 0.445 - px, abs(f)), across = own / n + 0.5;
    c *= (0.40 + 0.60 * join) * (1.0 - 0.34 * pow(abs(nx), 3.0)) * (1.0 - 0.10 * nx);
    float lit = exp(-pow((nx + 0.60) * 9.0, 2.0)), low = exp(-pow((nx - 0.74) * 11.0, 2.0)), long_ = 0.65 + 0.35 * sin(p.y * 2.1 + own * 0.35 + u.flow * 0.10);
    c += (c * 0.75 + album(stops, 1.0, 0.88) * 0.055) * lit * long_ * (0.75 + 1.5 * glint(s, hash1(float2(own, 2.0)), 0.16)) + c * 0.30 * low;
    // A snare passes across a stretch of it.
    for (int k = 8; k < 12; k++) { float4 e = s.hits[k]; if (e.x > 1.4 || e.y <= 0.0) continue; float o = (across - fract(e.w * 7.7)) * 7.0; c *= 1.0 + 0.55 * e.y * exp(-o * o) * smoothstep(0.0, 0.08, e.x) * exp(-e.x * 3.2); }
    return finish(c * 1.10, in.position, u);
}

// ------------------------------------------------------------- metal wall
// The side of a building hung with small metal plates, each free to swing.
// Every sound is a wind of its own over it.
static float gusts(float2 c, U u, S s) {
    // The wind that is always there: a long gust over it, broken up by smaller ones.
    float2 b = c + 0.55 * (float2(noise1(c * 0.9 + u.flow * 0.05), noise1(c * 0.9 + 17.0 - u.flow * 0.04)) - 0.5);
    float a = -0.16 + 0.50 * pow(0.5 + 0.5 * sin(dot(b, float2(1.35, 0.55)) - u.flow * 0.42), 3.0) + 0.30 * pow(0.5 + 0.5 * sin(dot(b, float2(-0.8, 1.6)) * 1.5 - u.flow * 0.55), 3.0);
    // The notes blow on it, low ones at one side and high ones at the other, each stretch leaning out as far as its own stand out.
    float note = clamp((b.x + 0.22 * b.y + 0.4) / 4.9, 0.0, 0.86); a = 0.55 * a - 0.42 + 1.7 * pow(softStand(s, note), 1.0) * (0.80 + 0.20 * sin(dot(b, float2(0.5, 2.1)) - u.flow * 0.6));
    for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 2.2 || e.y <= 0.0) continue; float turn = 0.5 * sin(e.w * 40.0), d = dot(c, float2(cos(turn), sin(turn))) * (fract(e.w * 9.0) < 0.5 ? 1.0 : -1.0) + 3.6 - e.x * 4.6; a += 0.85 * e.y * exp(-d * d * 1.4) * exp(-e.x * 0.9); }
    return a;
}
SCENE(wlMetalWall) {
    float2 p = at2(in.position, u); float3 d = normalize(float3(p, -1.55)); d.xz = turn2(d.xz, 0.40 + 0.02 * sin(u.flow * 0.05)); d.yz = turn2(d.yz, 0.17);  // (Straight on was tried: "nah metal wall was better before".)
    float2 at = d.xy / -d.z * 3.1; const float g = 0.056; float2 id = floor(at / g), f = fract(at / g) - 0.5, c = (id + 0.5) * g, px = fwidth(at / g);
    float own = hash1(id), lean = gusts(c, u, s) + 0.20 * (own - 0.5) + 0.7 * glint(s, own, 0.05), a = 1.15 * tanh(lean * 0.82);
    // Hung by its top edge: leaning out, less of it is seen and the dark behind shows under it.
    float tall_ = 0.93 * cos(a * 0.75), y = (0.465 - f.y) / tall_; float in_ = smoothstep(0.5, 0.5 - px.x * 1.4, abs(f.x) + 0.035) * smoothstep(1.0 + px.y, 1.0 - px.y, y) * smoothstep(-px.y, px.y, y);
    float up = 0.5 + 0.5 * a / 1.15, col = 0.15 * c.x + 0.11 * c.y + 0.26 * up + 0.03 * own + u.flow * 0.004;
    // What it mirrors: ground when it leans down, sky when it leans up, and the low sun in between.
    float3 sky = tint(stops, col, 0.10 + 0.74 * up * up), sun = mix(album(stops, 1.0, 0.93), float3(1.0), 0.40); sky = max(0.0, mix(float3(dot(sky, float3(0.21, 0.72, 0.07))), sky, 1.30));
    float3 mm = sky * (0.12 + 1.15 * up * up) + sun * (0.85 * exp(-pow((up - 0.86) * 7.5, 2.0))) * (0.45 + 0.55 * own); mm *= 0.78 + 0.30 * (1.0 - y) + 0.16 * (own - 0.5); mm += sun * 0.10 * up * smoothstep(0.14, 0.0, y);
    float3 back = album(stops, 3.0, 0.16) * 0.12; back *= 0.4 + 0.6 * smoothstep(1.0, 1.35, y); float3 o = mix(back, mm, in_);
    o *= mix(1.0, 0.62, smoothstep(0.2, 1.0, length(p * float2(0.62, 1.0)))); return finish(o * 1.05, in.position, u);
}

// ----------------------------------------------------------------- satin
// Heavy cloth lying in folds, moved from underneath by the sound.
static float crease(float x) { float r = cos(x * 0.5); return 1.0 - sqrt(r * r * 0.90 + 0.035); }
/// How loud it is about `x`, without a corner anywhere along it: cloth shows each one as a line.
static float softBand(S s, float x) {
    x = clamp(x, 0.0, 1.0) * 11.0; int k = int(x); float2 near = 0.0; float f = x - float(k); f = f * f * (3.0 - 2.0 * f);
    for (int i = 0; i < 6; i++) near += float2(s.bands[min(63, k * 5 + i)], s.bands[min(63, (k + 1) * 5 + i)]); return mix(near.x, near.y, f) / 6.0;
}
/// Which notes lie at a place on the cloth: low ones on one side, high ones on the other.
static float clothNote(float across) { return 0.42 + 0.40 * sin(clamp(0.95 * across, -1.5707, 1.5707)); }
static float cloth(float2 p, U u, S s, float4 low, float4 high) {
    float t = u.flow; float2 q = turn2(p, 0.62); q += 0.42 * (float2(noise1(p * 1.2 + float2(t * 0.030, 1.0)), noise1(p * 1.2 + float2(5.0, t * 0.026))) - 0.5); float h = 0.0;
    // Only the big folds play: each stretch of the cloth lifts its own as high as its part of the sound is loud, low notes
    // on one side and high ones on the other. (Ripples of their own for the snare and the spectrum "arent it", the owner.)
    float v = softStand(s, clothNote(q.x));
    h += (0.090 + 0.060 * low.x + 0.260 * v) * crease(q.x * 4.2 + 1.3 * sin(q.y * 1.4 + t * 0.10) + t * 0.10); h += (0.045 + 0.030 * low.y + 0.120 * v) * crease(q.x * 8.6 - 1.7 * sin(q.y * 2.1 - t * 0.12) - t * 0.13 + 1.0);
    h += (0.020 + 0.014 * low.z) * sin(q.x * 13.0 + q.y * 2.6 + 1.6 * sin(q.y * 2.9 + t * 0.2) + t * 0.24); h += 0.004 * sin(q.x * 23.0 - q.y * 5.0 + 1.3 * sin(q.y * 4.1) - t * 0.32);
    // A kick pushes up from underneath, softly and along the folds, each in a place of its own.
    for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 1.6 || e.y <= 0.0) continue; float2 from = float2((fract(e.w * 7.3) - 0.5) * 1.7, (fract(e.w * 13.1) - 0.5) * 0.8), d = turn2(p - from, 0.62) * float2(1.25, 0.48) + 0.12 * float2(sin(p.y * 3.1 + e.w * 9.0), 0.0); h += 0.120 * e.y * (1.0 - exp(-e.x * 20.0)) * exp(-e.x * 3.2) * exp(-dot(d, d) * 5.5); }
    return h;
}
SCENE(wlSatin) {
    float2 p = at2(in.position, u); float4 low = float4(lowNow(s), bandAt(s, 0.22), bandAt(s, 0.40), bandAt(s, 0.56)), high = float4(bandAt(s, 0.72), bandAt(s, 0.90), 0.0, 0.0); low *= low; high *= high; low.x += 0.30 * s.kick; const float e = 0.0025;
    float h = cloth(p, u, s, low, high); float2 g = float2(cloth(p + float2(e, 0), u, s, low, high) - h, cloth(p + float2(0, e), u, s, low, high) - h) / e; float3 n = normalize(float3(-g * 1.25, 1.0));
    float3 l = normalize(float3(-0.60, 0.55, 0.60)), k = normalize(l + float3(0, 0, 1)), weave = float3(turn2(float2(1, 0), -0.62), 0.0); weave = normalize(weave - n * dot(weave, n)); float th = dot(weave, k), sheen = pow(saturate(1.0 - th * th), 9.0) * pow(saturate(dot(n, k)), 2.0), tight = pow(saturate(dot(n, k)), 34.0), dif = saturate(dot(n, l)), fold = smoothstep(0.02, 0.22, h);
    float hue = 0.13 * p.x + 0.10 * p.y + 0.25 * h + u.flow * 0.0035; float3 a = album(stops, hue * 5.0, 0.44) * 0.72, b = album(stops, (hue + 0.16) * 5.0, 0.68) * 0.95; a = max(0.0, mix(float3(dot(a, float3(0.21, 0.72, 0.07))), a, 1.25)); b = max(0.0, mix(float3(dot(b, float3(0.21, 0.72, 0.07))), b, 1.20));
    float3 c = mix(a, b, saturate(0.5 + 0.9 * n.x)) * (0.06 + 0.70 * dif) * (0.30 + 0.70 * fold); c += mix(b, float3(1.0), 0.10) * sheen * 0.42 * (0.4 + 0.6 * fold) * (0.62 + 0.95 * sungNow(s) + 0.30 * s.kick) + mix(b, float3(1.0), 0.6) * tight * (0.28 + 0.50 * sungNow(s));
    // Hi-hats run along the brightest edges of the folds.
    c += mix(b, float3(1.0), 0.7) * tight * 0.9 * s.hat * smoothstep(0.35, 0.8, 0.5 + 0.5 * sin(p.x * 5.0 - p.y * 3.0 + u.flow * 3.0));
    float up = softStand(s, clothNote(turn2(p, 0.62).x)); c *= (0.36 + 1.85 * up) * mix(1.0, 1.5, s.state.y); c *= 0.985 + 0.03 * sin(dot(in.position.xy, float2(0.9, 1.3))); return finish(c * 1.35, in.position, u);
}

// ----------------------------------------------------------- northern lights
constant uint northStars[900] = {
3209069013u,4282825292u,3214911656u,3216005506u,3212392618u,3209507388u,3214237910u,2141034776u,2136439171u,2137102646u,4290212936u,1068628677u,1068546720u,1061942316u,3215440437u,2136214280u,3211954568u,3215991770u,4288932451u,2142194717u,4288119342u,2136726266u,3213062631u,2139505144u,4288244328u,2142131401u,4289219506u,2139509270u,3211541109u,2137400054u,
4288605027u,2141002587u,4287826671u,1066457854u,3211387762u,4289158471u,2141523202u,3209630268u,3197997424u,3194532314u,1034898354u,3160046593u,4239792792u,2091203418u,2086261493u,4218188096u,3148101914u,3129883422u,3130690189u,981871201u,980461643u,2053421986u,3112798468u,2037928533u,2038710786u,3114906651u,3113865873u,3109487605u,2036152572u,4189543320u,
949895679u,951687863u,2018901041u,951524032u,2023951217u,2018706541u,2021030591u,4155994670u,2005350937u,929016479u,4138365138u,915061138u,1984527080u,3064570360u,1990761474u,916601540u,912708523u,3062616375u,4136177900u,1987496535u,900415628u,4116190065u,4121865333u,1974870289u,899291537u,3025296275u,3031814970u,1956461008u,884128036u,884535861u,
3024278594u,1957049111u,883014063u,867230669u,3009585987u,860760462u,4086641225u,865006147u,865925661u,3011424783u,3013020080u,1924051386u,850053700u,850471418u,845380534u,4070623392u,843690702u,4068534616u,1922671193u,1922919050u,2996189710u,2997549844u,848159068u,850895906u,1922902414u,828126151u,2980457563u,2976104814u,2974384763u,4050113283u,
1901519094u,1884982095u,1889022362u,815399375u,810035674u,4037587903u,4031044449u,817054012u,4021289632u,794603850u,2945674065u,2944637552u,1868880765u,800565622u,798994795u,2945432315u,1869877920u,1873619226u,2929664688u,2930332376u,1851266169u,2929785673u,3998755719u,2931136944u,3980915692u,1835428328u,2906854518u,1836997159u,761962918u,1840337230u,
2912445223u,1834470287u,3982013416u,1834640179u,3983420107u,1838393922u,1837550141u,3988271502u,1835254552u,747766071u,1822132725u,2895751917u,1820629591u,1822742923u,2893865546u,2896505829u,3964822517u,1822275986u,749120108u,745226475u,3964896129u,3969345682u,727923137u,730942599u,733243913u,732871539u,731795959u,3948932253u,3953781759u,2878956361u,
1802181523u,731242890u,1801785941u,733024936u,3950922132u,2878456546u,1805769546u,2879165215u,1801912928u,3934597678u,715477809u,714903954u,3931540590u,1785828517u,2862197558u,1788199406u,716462440u,3930760090u,1785645317u,2863214961u,2863760261u,1788158557u,2859455249u,715654154u,2862600697u,2862785043u,2861502978u,716245708u,2862470009u,1787861425u,
1785731372u,715647383u,3930643526u,710364021u,1771750269u,696141997u,1771123391u,2845422256u,1769712342u,3918039500u,699202508u,1768518036u,2842141367u,3915369201u,1771825954u,2846548905u,3920196865u,1767525448u,1770768624u,1772835488u,1767950652u,1768901316u,698593961u,2841840267u,697492054u,699400826u,682683299u,2829945897u,1755920916u,682179280u,
2827280912u,682932834u,2826058034u,1755093725u,682169375u,3903635884u,1750082195u,683136057u,658781363u,2808129962u,660478444u,3882733917u,2807640759u,1732527313u,660955773u,2809438867u,1732791469u,1734497102u,1733804843u,1738322152u,3880846075u,2812084433u,665687046u,2811542247u,2794740172u,1716581394u,643545541u,3869879207u,1719802011u,646644101u,
2795024627u,2793835246u,649052972u,2794812006u,1720553905u,1701066896u,3849980602u,625785700u,2778020397u,1701851700u,3851557436u,1700282646u,3849656895u,1701794481u,2778032839u,2777504100u,632151219u,3846800152u,1701450256u,1701861781u,2779310950u,2773819995u,2773867374u,1702609552u,2773889382u,1704932133u,1701050808u,2774852621u,1706326400u,2757728825u,
2758431612u,1684828767u,614749095u,2756616644u,1683072097u,1687706194u,2757522422u,614716250u,2761118418u,1683814898u,1686076090u,615710993u,3836686988u,614888141u,609356100u,2757016254u,2762633522u,2761487121u,613984684u,1688452042u,1688449765u,2762709729u,1669745107u,2740517563u,1667437381u,1671306102u,597058009u,1668489816u,597061878u,599356175u,
3814346053u,1670111826u,598338017u,593715926u,3817863730u,594751832u,2739792934u,1667742179u,3814076828u,598909698u,598715242u,2745254406u,1669378606u,597680818u,1668422633u,595393544u,2746025041u,2743894590u,1669505466u,1666685451u,3813242039u,1670458211u,592389209u,577568893u,2723167410u,577736982u,577110658u,1655185824u,1654037195u,575673590u,
3800863477u,1655102648u,582046410u,1651978711u,2728550698u,2727060024u,1651022549u,581600459u,1651550770u,2726164722u,2723794253u,1655180329u,1655495124u,2728553238u,2725204777u,2708124501u,565093547u,3781190851u,1638916320u,2712216434u,3779423305u,559197215u,3780108650u,3782347398u,1633286786u,3786222015u,1638261313u,3784432217u,2710335994u,2710938086u,
3779509305u,1638956027u,1637415746u,1636588056u,1637987091u,2710352453u,3784039002u,565365114u,2710057453u,1633835755u,562477524u,565224173u,1633195101u,2710909376u,563677574u,564757115u,564640907u,562858401u,3780726033u,1634573074u,2708099781u,2707497552u,2692344286u,2689849976u,3768055054u,3763485734u,2696596535u,548901278u,1619456623u,3766018713u,
2696545167u,547365469u,548154225u,2689811440u,1618952848u,3769424485u,541736081u,3769131173u,2692528851u,543336992u,2691662263u,547396154u,3762842487u,3764736299u,1621734499u,1615461359u,2694457971u,1619984830u,547545810u,1615911642u,2689324267u,546539858u,3766209012u,546095561u,2691000892u,2690464715u,546945784u,1621312435u,1618002955u,2691469750u,
1615873169u,2690607623u,1618561357u,546976416u,1621177049u,2693304742u,1616810987u,2691510950u,2692338352u,2692993622u,2677855017u,530959350u,531833263u,1600415982u,2678559961u,526144218u,2676630077u,531211135u,1605788524u,1604223761u,3751369382u,1603377476u,531209399u,2673161328u,530928089u,526936377u,2678000531u,526949500u,1601874406u,530207297u,
1602599419u,2674899239u,1598958265u,3747766686u,531587923u,1604399630u,526672295u,2674741755u,2673230989u,1599836634u,1604850947u,3747183163u,530174517u,531505776u,2673732140u,1605499535u,2678027146u,530885231u,1603934694u,531610051u,530508441u,2675042986u,1604129269u,3733856997u,2660770517u,509246237u,3736363362u,513952547u,514304811u,514421768u,
3734487909u,2658685993u,3735704040u,1584484936u,1584870036u,1588847709u,1585730079u,1583675755u,2662408628u,2661657793u,1584902321u,2661094213u,514687313u,2660192783u,1585492572u,509876957u,2660200837u,1588011439u,3734076031u,3735405309u,2661220936u,1587221248u,1588245547u,514834903u,1582519384u,3735257964u,2656193535u,515142757u,2661109845u,508946999u,
2640138772u,1570376156u,1569866360u,2641640019u,497620244u,1568406522u,498099287u,494068906u,2642522552u,2643794481u,2641128431u,493937115u,2642326210u,1570943995u,1569642956u,2642936457u,2642135850u,3716624627u,2640491070u,2641467877u,1569624637u,1566679515u,497040024u,2640007936u,2644757586u,1567175274u,1569116774u,1569813216u,3714828559u,1566151506u,
3717329461u,1568551379u,2644925637u,2644474200u,1567195872u,497353467u,495995666u,497556283u,3718216134u,2644249226u,1565611098u,2640604110u,2644331326u,2643950109u,496599543u,3718310961u,1569794854u,495626581u,2644720104u,2642499914u,1568435119u,1571601125u,2643269843u,1566478970u,1555200682u,1553959661u,1548115109u,478802148u,2624205145u,2627201642u,
2626806386u,1553453367u,1548782752u,1548622714u,3698629333u,1551194736u,1555113100u,481560823u,2623247052u,1553203727u,480819722u,474808644u,476690985u,479031975u,2628942745u,2626839242u,475704186u,2627902510u,2626056869u,3700967931u,476545613u,1553197478u,3696833556u,479830557u,1549431702u,1552335484u,477288964u,480047719u,2627582572u,2628317563u,
480764400u,480402085u,479158579u,2625542649u,475839086u,475808436u,2622383228u,478001609u,2624790976u,480555972u,477157809u,2621849982u,1550690477u,480447271u,2625825567u,1552791999u,481102954u,477387185u,2624404064u,2625966529u,480226051u,482102052u,3699530857u,2611278955u,1537045532u,1535466105u,1535939122u,465316480u,2609945210u,464855513u,
3679126320u,463606561u,1534405175u,460383048u,2609087028u,463493932u,463473360u,1532971995u,2606365481u,2610516677u,2610383696u,1535682964u,1535740427u,2608689773u,2606566214u,3680112017u,1531996545u,2607995586u,1537555504u,1537340288u,2606582705u,1536240368u,1537377207u,464787956u,2610031207u,2609531489u,2607799003u,459166629u,3683203592u,458941302u,
1534669414u,459999561u,1531099997u,1537491954u,2610215520u,2608188031u,1532201711u,2610268933u,3680457579u,463287567u,3679738563u,465031808u,462945379u,2604858474u,458332637u,1536086802u,2608212423u,2591533617u,2592770682u,446622590u,447302665u,1518498361u,2590712127u,1517527838u,445448645u,1518302410u,1519395286u,1519266241u,2592359189u,1521652799u,
2592887841u,447265362u,446706252u,2591574769u,2591828442u,441953441u,3665740411u,446732808u,2589768645u,447052186u,1517427279u,1517720012u,2588822709u,2593405495u,1518011030u,448189550u,3663767757u,447392775u,442021140u,1516764067u,442524518u,1518918279u,1519354499u,2593387720u,2594120252u,2592430644u,3668210178u,2593956733u,445557143u,442397811u,
1517935345u,2593201169u,1518418448u,3667031329u,1520925301u,1519413815u,2590204400u,3663162256u,2592948780u,2594001597u,445139533u,444703235u,2594662887u,1520491410u,3664505435u,443556431u,440888027u,2589836171u,2591353587u,447259291u,447757019u,447103887u,3662586602u,1500836452u,1498600180u,1504389504u,3649710551u,2576364186u,430314025u,427540846u,
2576876323u,1500029251u,3652415886u,3651079129u,1499965957u,2572458993u,426289979u,430164734u,2572356240u,431188852u,1503474428u,431383395u,426381972u,430502527u,427746036u,1503601312u,2574606932u,2576618113u,1501098689u,429476320u,1499261537u,1501260342u,2577171712u,3648879815u,3651070968u,2574428811u,1499748803u,3648697116u,430256649u,431378980u,
1497670855u,429064651u,1502409349u,428284249u,2573208426u,430158606u,2573662852u,3648289306u,1503787971u,2573975956u,3651488998u,2572952544u,430246979u,426879502u,1500187141u,3646698420u,430934896u,1502943970u,1499188164u,3650142779u,424889385u,430015423u,430226274u,2576374456u,2574502176u,1499832983u,2576310971u,1499982650u,1500373630u,2573750918u,
1498307722u,2577898763u,1502700180u,1503140638u,1501612573u,424434431u,2576532065u,428355970u,427399667u,2577998816u,431211265u,431080076u,429554301u,1500996234u,1503532285u,1500709482u,1501737616u,430291681u,424923946u,425820590u,430830000u,425204513u,1502313553u,430097418u,1485775540u,1485480455u,414210603u,1482294491u,409186898u,1484137102u,
413967542u,2559554171u,2556611328u,3633484518u,413164094u,2561903528u,2555325571u,2557475515u,413299385u,2556031497u,2560254750u,2556814120u,1484341650u,409277098u,413883377u,413852740u,1484497311u,2557106948u,2560267122u,1487671821u,2556410682u,2557934383u,408967813u,3631825595u,1482201499u,411275958u,2557882953u,2555712067u,1483035372u,2557803530u,
};
// ================================================== Northern Lights
// Two lit tents under the northern lights, from one photograph parted into its layers (Tools/northern-lights.swift): the sky
// without its stars, the stars by themselves, and what stands on the ground with the gaps between its twigs. Between the stars
// and the trees hang curtains: sheets of rays standing on lines 100 km up, seen from where the camera stood, so that they
// draw together overhead, lie flat far off, and shine where a fold is seen along its length. The spectrum lies along them.

constant float northWide = 1.50196, northFrom = 0.47979, northRest = 0.52021, northSkyTo = 0.85919;   // the photograph's shape, where the ground's part begins and how high it is, how far down the sky's goes
constant float northLens = 0.615, northUp = 0.4556, northLevel = 0.8902;                                // its lens in heights of the picture, and how far up it looks
static float northBig(float wide) { return max(1.0, wide / northWide); }
static float northDrop(float wide) { return 0.306 * (1.0 - 1.0 / northBig(wide)); }
/// Where in the photograph a place on screen is: it fills it, and what it loses it loses mostly at the top.
static float2 northAt(float2 p, float wide) { float2 uv = 0.5 + float2(p.x / northWide, -p.y) / northBig(wide); uv.y += northDrop(wide); return uv; }
/// And back, for what is drawn in pieces: `x` and `y` in heights of the photograph from its middle, upwards.
static float2 northOn(float2 at, U u) { float wide = u.size.x / u.size.y, big = northBig(wide); return float2(at.x * big * 2.0 / wide, (at.y + northDrop(wide)) * big * 2.0); }
/// The photograph as it is: no curve is laid over it. Given in light, or as shown.
static half4 northShown(float3 c, float4 position, U u) { c = max(c, 0.0); float grey = dot(c, float3(0.2126, 0.7152, 0.0722)); c = max(0.0, mix(float3(grey), c, u.vividness)); return half4(half3(clamp(c + (hash1(position.xy) - 0.5) / 255.0, 0.0, 1.0)), 1.0h); }
static float3 northLinear(float3 c) { return c * c * (0.75 * c + 0.25); }
static float3 northEye(float3 c) { return pow(max(c, 0.0), float3(1.0 / 2.2)); }

/// How strongly the sound at `x` (0 low, 1 high) is there: a little for being loud, and most for coming in.
static float northLoud(S s, float x) {
    float now = bandAt(s, x), bed = 0.5 * (heard(s, 0.22, x) + heard(s, 0.55, x));
    return mix(0.62 * crisp(now) + 2.2 * max(0.0, now - 0.93 * bed), 0.10 + 1.9 * now * now, s.state.y) * (1.0 - 0.6 * s.state.x);
}
/// With nothing playing, light runs along them by itself, in slow waves.
static float northWave(S s, float l, float t) { float w = noise1(float2(l * 0.42 - t * 0.62, t * 0.17)), v = noise1(float2(l * 0.30 + t * 0.40, 5.0 - t * 0.13)); return mix(1.0, 0.46 + 1.45 * smoothstep(0.25, 0.75, w) * (0.45 + v), s.state.y); }
/// What the photograph's own light is, and the album's beside it: strong and clear, as a lit gas is.
constant float3 northGreen = float3(0.50, 0.94, 0.33);
/// (A cover without any leaves it to the sky's own: `own`.)
static float3 northClear(float3 c, float3 own) { c = northEye(c); float top = max3(c.r, c.g, c.b), low = min3(c.r, c.g, c.b); float3 clear = (c - 0.72 * low) / max(0.05, top - 0.72 * low); return mix(own, clear, smoothstep(0.06, 0.24, (top - low) / max(top, 0.05))) * 0.95; }
/// The light at a place along a curtain: green, one of the album's, green, another.
static float3 northInk(Stops stops, float l, float t, float high) {
    float z = fract(0.110 * l + 0.010 * t + 0.10 * noise1(float2(l * 0.6, t * 0.05)) + 0.10) * 4.0, k = floor(z), f = smoothstep(0.25, 0.65, z - k);
    float3 a = northClear(album(stops, 0.0 + high, 0.72), float3(0.34, 0.92, 0.80)), b = northClear(album(stops, 2.0 + high, 0.70), float3(0.58, 0.46, 0.96)), g = high > 0.0 ? float3(0.62, 0.30, 0.62) : northGreen;
    float3 from = k == 0.0 ? g : k == 1.0 ? a : k == 2.0 ? g : b, to = k == 0.0 ? a : k == 1.0 ? g : k == 2.0 ? b : g; return mix(from, to, f);
}

// ------------------------------------------------ the stars
struct NorthStar { float4 position [[position]]; float size [[point_size]]; float3 ink [[flat]]; float2 core [[flat]]; };
vertex NorthStar wlNorthStar(uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]]) {
    // Three times round: what the photograph does not show has others like them.
    uint k = n % 900, copy = n / 900, star = northStars[k]; float r = float(star & 2047u) / 2047.0 * 1.30, a = float((star >> 11) & 8191u) / 8192.0 * 6.2831853 - 3.1415927, much = float((star >> 24) & 63u) / 63.0; uint hue = star >> 30;
    float own = fract(float(n) * 0.61803399 + 0.17); if (copy > 0) { a += float(copy) * 2.0944 + 0.5 * (own - 0.5); r += 0.05 * (fract(own * 91.7) - 0.5); much *= 0.94; }
    NorthStar o; o.position = float4(0.0, 0.0, -2.0, 1.0); o.size = 1.0; o.ink = 0.0; o.core = 1.0;
    float2 at = float2(0.04, 0.53) + r * float2(sin(a), -cos(a)); if (copy > 0 && abs(at.x) < 0.75 && at.y < 0.5 && at.y > 0.0) return o;
    a += 0.0010 * u.time; at = float2(0.04, 0.53) + r * float2(sin(a), -cos(a)); if (at.y < -0.33 || abs(at.x) > 0.80 || at.y > 0.52) return o;
    // The air makes them tremble, the lower the more; a hat catches a few of them.
    float t = u.time * (1.1 + 1.7 * own), low = smoothstep(0.35, -0.25, at.y), tremble = 1.0 + (0.16 + 0.26 * low) * (sin(t * 2.3 + own * 60.0) + 0.7 * sin(t * 3.7 + own * 97.0)) * 0.8, spark = min(1.0, 1.7 * glint(s, own, 0.13));
    float show = u.size.y * u.pixelScale.y / 900.0, core = (0.43 + 0.56 * much * much + 0.62 * spark) * pow(show, 0.85); float3 c = hue == 0 ? float3(0.74, 0.84, 1.0) : hue == 1 ? float3(0.95, 0.97, 1.0) : hue == 2 ? float3(1.0, 0.92, 0.80) : float3(1.0, 0.80, 0.62);
    o.position = float4(northOn(at, u), 0.5, 1.0); o.size = ceil(core * 5.6 + 1.5); o.core = float2(core, o.size); o.ink = c * min(1.0, (0.10 + 0.95 * much * much) * tremble + spark * (0.75 + 0.4 * much)) * (1.0 - 0.45 * low); return o;
}
fragment half4 wlNorthStarFragment(NorthStar in [[stage_in]], float2 at [[point_coord]]) { float2 d = (at - 0.5) * in.core.y / in.core.x; return half4(half3(in.ink * exp(-0.5 * dot(d, d))), 0.0h); }

// ------------------------------------------------ the curtains
struct NorthRay { float4 position [[position]]; float high [[centroid_perspective]], tall [[centroid_perspective]], kick [[centroid_perspective]], reach [[centroid_perspective]], edge [[flat]]; float3 ink [[centroid_perspective]], top [[centroid_perspective]]; };
/// Where the foot of curtain `k` runs, seen from above (across and away, in hundreds of kilometres), at `l` along it.
static float2 northPath(int k, float l, float t, float bass) {
    float2 p; float big, small;
    if (k == 0) { p = float2(l, 2.20 + 1.9 * smoothstep(-3.6, 0.6, l)); big = 0.42; small = 0.17; }
    else if (k == 1) { p = float2(l, 3.9 - 0.36 * l + 0.03 * l * l); big = 0.36; small = 0.15; }
    else { p = float2(l * 1.9, 7.6 + 4.2 * noise1(float2(l * 0.42 + 3.0, t * 0.03))); big = 0.44; small = 0.34; }
    float f = float(k) * 7.3, loose = (0.62 + 0.75 * bass), here = noise1(float2(l * 0.45 - t * 0.050 + f, t * 0.045)), some = noise1(float2(l * 0.80 + t * 0.040 + f, 9.0 - t * 0.06));
    float a = l * 1.9 - t * 0.150 + 2.2 * noise1(float2(l * 0.30 + f, t * 0.05)), b = l * 5.6 + t * 0.32 + 2.5 * noise1(float2(l * 0.9 - f, t * 0.10));
    // It lies over itself where a fold is deep, and is nearly straight elsewhere.
    float deep = big * loose * (0.35 + 1.15 * smoothstep(0.25, 0.75, here)), shallow = small * (0.7 + 0.5 * bass) * smoothstep(0.35, 0.80, some);
    return p + float2(-0.95 * sin(2.0 * a), 1.25 * sin(a)) * deep + float2(-0.95 * sin(2.0 * b), 1.0 * sin(b)) * shallow;
}
constant int northColumns = 560;
vertex NorthRay wlNorthCurtain(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    int k = n < 5 ? 0 : n < 8 ? 1 : 2, sheet = k == 0 ? int(n) : k == 1 ? int(n) - 5 : int(n) - 8; float sheets = k == 0 ? 5.0 : k == 1 ? 3.0 : 2.0, f = float(k);
    float q = float(v / 2) / float(northColumns - 1), l = k == 0 ? mix(-6.2, 6.8, q) : k == 1 ? mix(-1.6, 6.0, q) : mix(-6.4, 6.4, q), t = u.flow, thick = (float(sheet) + 0.5) / sheets - 0.5; thick += 0.45 / sheets * sin(float(sheet) * 2.4 + f);
    float own = t + 0.5 * thick; float2 p = northPath(k, l, own, s.bass), d = northPath(k, l + 0.012, own, s.bass) - northPath(k, l - 0.012, own, s.bass); float along = max(length(d), 1e-4); d /= along;
    // A sheet has a thickness: several, one behind the other.
    p += normalize(float2(p.y, -p.x)) * thick * (0.10 + (k == 2 ? 0.05 : 0.026) * p.y);
    NorthRay o; o.edge = k == 0 ? 0.085 : k == 1 ? 0.13 : 0.24;
    // How it lies to the eye: along its length there is more of it to look through.
    float side_ = abs(dot(float2(-d.y, d.x), normalize(p))), stack = smoothstep(0.0, 0.92, side_) * 1.15 / sqrt(side_ * side_ + 0.30);
    // Which part of the sound a place is: low at the left of the picture, high at the right.
    float3 foot = float3(p.x, 1.0, p.y); float x = clamp(0.5 + northLens * foot.x / (northUp + foot.z * northLevel) / northWide, -0.1, 1.1), loud = northLoud(s, 0.04 + 0.90 * (k == 1 ? 1.0 - x : x));
    // Rays: patches that come and go, bundles in them, fine ones in those, all running along it.
    float patch = smoothstep(0.22, 0.72, noise1(float2(l * 0.85 - t * 0.10 + f * 5.0, t * 0.11 + f))), bundle = noise1(float2(l * 4.6 - t * 0.42 + f * 3.0 + thick * 0.7, t * 0.35)), fine = noise1(float2(l * 13.0 + t * 0.8 + thick * 4.0, t * 0.9 + f)), hair = noise1(float2(l * 25.0 - t * 1.1 + thick * 37.0, t * 1.4 + thick * 9.0));
    float ray = (0.35 + 1.45 * bundle * bundle) * (0.50 + 0.80 * fine) * (0.76 + 0.48 * hair);
    // A snare: rays leap up over a stretch of it, another each time, some of them higher than others.
    float leap_ = 0.0; for (int e = 8; e < 12; e++) { float4 hit = s.hits[e]; if (hit.x > 1.6 || hit.y <= 0.0) continue; float c = mix(-2.6, 3.4, fract(hit.w * 7.31 + f * 0.37)), w = (l - c) / 1.15; leap_ += hit.y * exp(-w * w) * smoothstep(0.0, 0.11, hit.x) * exp(-hit.x * 2.7); }
    // A kick: a brightening that runs out both ways along the foot of it.
    float kick = 0.0; for (int e = 0; e < 4; e++) { float4 hit = s.hits[e]; if (hit.x > 1.8 || hit.y <= 0.0) continue; float c = mix(-1.8, 2.4, fract(hit.w * 5.17 + f * 0.29)), away = abs(l - c) - 4.2 * hit.x; kick += hit.y * smoothstep(0.0, 0.05, hit.x) * exp(-hit.x * 1.7) * (away > 0.0 ? exp(-away * away * 5.0) : exp(-away * away * 0.9)); }
    kick *= 1.0 - 0.6 * s.state.y;
    float ends = smoothstep(0.0, 0.10, q) * smoothstep(1.0, 0.90, q), strong = k == 0 ? 0.95 : k == 1 ? 0.50 : 0.50;
    float power = northWave(s, l + 0.7 * f, u.time) * strong * ends * stack * (0.38 + 0.72 * patch) * ray * (0.24 + 1.05 * loud + 0.9 * leap_ * (0.4 + fine)); power = 0.66 * (1.0 - exp(-power / 0.66));
    o.tall = 0.15 + 0.20 * bundle + 0.40 * loud * (0.25 + 1.0 * bundle) + 0.70 * leap_ * (0.20 + 1.1 * fine) + 0.06 * s.pad;
    o.kick = strong * ends * stack * kick * (0.45 + 0.8 * fine) * (0.4 + 0.6 * patch) / sheets * 2.6;
    // (No higher than there is anything to see of it.)
    o.reach = min(4.2, 0.9 + 3.6 * o.tall); float h = (v & 1) ? o.reach : 0.0; float3 at = float3(p.x, 1.0 + h, p.y); float z = at.y * northUp + at.z * northLevel; o.high = h;
    o.position = float4(northOn(northLens * float2(at.x, at.y * northLevel - at.z * northUp) / z, u), 0.5, 1.0) * z;
    float3 ink = northInk(stops, l + 3.0 * f, u.time, 0.0); o.ink = ink * power / sheets; o.top = northInk(stops, l + 3.0 * f, u.time, 1.0) * power / sheets * 0.80; return o;
}
// ------------------------------------------------ what stands before it all
struct NorthLand { float4 position [[position]]; float lampA [[flat]], lampB [[flat]], gust [[flat]]; float3 left [[flat]], mid [[flat]], right [[flat]]; };
/// The light in a tent: the voice, as a lamp behind cloth. The second hears it a little later, and more of how high it sings.
static float northLamp(S s, float ago, float high, float t, float own) {
    float2 now = sung(s, ago), was = sung(s, ago + 0.12); float v = 0.5 * (now.y + was.y) * mix(1.0, 0.55 + 0.9 * now.x, high), alone = 0.66 + 0.17 * sin(t * (0.75 + 0.16 * own) + own * 4.0) + 0.05 * sin(t * (1.7 + own) + own);
    return mix(0.13 + 1.08 * v, alone, s.state.y) + 0.035 * (noise1(float2(t * 3.1, own * 9.0)) - 0.5);
}
vertex NorthLand wlNorthLand(uint v [[vertex_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    const float2 at[6] = { float2(-1, 0), float2(1, 0), float2(-1, 1), float2(1, 0), float2(1, 1), float2(-1, 1) }; NorthLand o; float top = northOn(float2(0.0, 0.5 - 0.50), u).y; o.position = float4(at[v].x, mix(-1.0, top, at[v].y), 0.5, 1.0);
    o.lampA = northLamp(s, 0.03, 0.0, u.time, 1.0); o.lampB = northLamp(s, 0.17, 1.0, u.time, 2.3); o.gust = 0.7 + 0.5 * noise1(float2(u.time * 0.23, 1.0)) + 0.35 * s.bass;
    float a = 0.0, b = 0.0, c = 0.0; for (int k = 0; k < 5; k++) { float f = float(k); a += northLoud(s, 0.04 + 0.06 * f); b += northLoud(s, 0.36 + 0.06 * f); c += northLoud(s, 0.66 + 0.06 * f); }
    float kick = 0.55 * s.kick * (1.0 - s.state.y); o.left = northInk(stops, -3.2, u.time, 0.0) * (0.30 + 0.17 * a + kick) * northWave(s, -3.2, u.time); o.mid = northInk(stops, 0.2, u.time, 0.0) * (0.30 + 0.17 * b + kick) * northWave(s, 0.2, u.time); o.right = northInk(stops, 3.0, u.time, 0.0) * (0.30 + 0.17 * c + kick) * northWave(s, 3.0, u.time); return o;
}
/// In a tent (0...1), and how far up it.
static float2 northTent(float2 at, float4 top, float4 foot) { float e = (at.y - top.z) / (foot.z - top.z); if (e < -0.05 || e > 1.05) return 0.0; float l = mix(top.x, foot.x, e), r = mix(top.y, foot.y, e); return float2(smoothstep(-2.5, 1.0, at.x - l) * smoothstep(-2.5, 1.0, r - at.x) * smoothstep(1.03, 0.98, e), 1.0 - e); }
// ---------------------------------------------------------------- misty lake
// ================================================== Misty Lake
// A village on a hillside over a still lake, the hill's top lost in low cloud, from one photograph
// (Tools/misty-lake.swift, misty-lake-rows.swift) of a grey day, brought into the blue hour after sunset. The cloud was taken off the
// hill, and what the photograph had of it is how far back each place is: the cloud here is its own, and
// drifts over the hill, thicker the further back, holding the last light in the album's colours. Below it fog
// lies in level banks between the rows of trees and houses, and two ridges behind come and go in it. The
// houses' own panes, as the photograph has them, are lit from the rooms behind them: a few on a quiet
// evening, more of them, one after another, the fuller the song gets. All of it is mirrored in the lake,
// whose ripples break it: each stretch of water shivers with its own part of the sound, a kick is a ring
// where something touched the water, a snare a gust running over it, hats glint on it, the bass swells
// the cloud's light and the voice lights it from inside behind the hill's top.

/// The water's edge, and how much of the height the hill's picture has, in shares of a 16:9 picture's height.
constant float mistShore = 0.565, mistTall = 0.3835, mistWide = 16.0 / 9.0;
static float mistFit(U u) { return mistWide / max(u.size.x / u.size.y, 4.0 / 3.0); }
struct MistSky { float3 one, two, three, inside, low; float swell, voice, drift, rest; };
#define MIST texture2d<float> hill, texture2d<float> depth, texture2d<float> lamps, texture2d<float> owners, texture2d<float> cloud, texture2d<float> ripple, texture2d<float> rows
#define MISTS hill, depth, lamps, owners, cloud, ripple, rows
/// The tiles, smooth however far they are drawn out.
static float mistTile(texture2d<float> t, float2 p, float soft) { constexpr sampler s(filter::linear, mip_filter::linear, address::repeat); float n = 512.0 * exp2(-floor(soft)); p = p * n + 0.5; float2 i = floor(p), f = p - i; f = f * f * (3.0 - 2.0 * f); return t.sample(s, (i + f - 0.5) / n, level(floor(soft))).r; }

/// The cloud's own light at `uv` (x across, y down): two or three of the album's colours beside each other in the blue of the hour.
static float3 mistAir(float2 uv, float heap, float side, MistSky k, S s) {
    float x = uv.x + 0.28 * (side - 0.5), low = smoothstep(-0.10, 0.34, uv.y);
    float3 tone = mix(k.one, k.two, smoothstep(0.12, 0.62, x)); tone = mix(tone, k.three, smoothstep(0.55, 1.02, x + 0.25 * (0.4 - uv.y)));
    // (Two colours that meet would be grey between them.)
    tone = max(0.0, mix(float3(dot(tone, float3(0.25, 0.60, 0.15))), tone, 1.38));
    // (The last of the light lies low, over the hill; higher up the night is coming.)
    float light = mix(0.16, 1.0, low * low) * (0.16 + 1.55 * heap); float2 d = (uv - float2(0.50, 0.25)) / float2(0.27, 0.115);
    float3 c = (tone * 1.25 * k.swell + k.low * 0.62) * light;
    // (Its underside is lit from the village: each stretch of it by its own part of the sound, low at the left.)
    float part = clamp(uv.x * 0.90 + 0.04 + 0.35 * (side - 0.5), 0.0, 1.0), under = (uv.y - 0.275) / 0.105, loud = (bandAt(s, part) + heard(s, 0.05, part) + heard(s, 0.10, part)) / 3.0;
    c += (tone * 0.75 + float3(0.050, 0.026, 0.010)) * 0.95 * crisp(loud) * (1.0 - k.rest) * exp(-under * under) * (0.15 + 1.1 * heap);
    return c + k.inside * k.voice * exp(-dot(d, d)) * (0.35 + 1.0 * heap);
}
/// How bright the lamp in room (or on post) `id` is: 0 for a dark house, 1 as it is by itself.
/// People turn lamps on and off, one room at a time, each at hours of its own; the fuller the song has been, the later they
/// stay up, a third again of them in a loud one. Each room hears it with a delay of its own, so that no two houses light up at
/// once, and no lamp keeps time: what is on stays on, and burns a very little brighter with the notes.
static float mistLight(float id, bool tube, U u, S s, float rest) {
    if (id > 242.5) return 1.0;
    float own = fract(id * 0.61803 + 0.21), other = fract(id * 0.75488 + 0.37), third = fract(id * 0.56984 + 0.11), t = u.time;
    float home = 0.5 + 0.5 * sin(t * (0.016 + 0.022 * own) + other * 40.0), now = 0.0, late = 0.0;
    if (rest < 0.99) {
        // Four and a half seconds of the song, up to one and a half back, in and about the room's part of it. (Always the same rows as they grow
        // old, every other one, each let in and out softly: rows picked by their age alone would beat with the song's beat.)
        int part = 11 + int(third * 42.0), newest = int(s.info.y), from = int(38.0 * fract(other * 7.0)), first = newest - from; first -= first & 1; float all = 0.0;
        for (int j = 0; j < 60; j++) { int row = first - 2 * j; float old = (float(newest - row) + s.info.x - float(from)) / 118.0, w = max(0.0, old * (1.0 - old)); row = (row + 320) % 160; w *= w; all += w; late += w * s.history[row * 64 + part + (row * 4) % 21 - 10]; }
        late /= all; now = 0.5 * (heard(s, 0.05, float(part) / 63.0) + heard(s, 0.20, float(part) / 63.0));
    }
    float edge = mix(0.040, 0.012, rest), there = smoothstep(-edge, edge, 0.42 * home + mix(0.215 + 0.15 * late, 0.275, rest) - (0.30 + 0.66 * own));
    // (A television is as bright as its picture.)
    return there * (tube ? 0.35 + 0.65 * noise1(float2(t * 1.6, id)) + 0.25 * now : mix(0.90 + 0.14 * now, 0.94 + 0.06 * sin(t * (0.3 + 0.4 * other) + own * 30.0), rest));
}
/// Thin mist at the foot of the trees and on the water, going the other way; `d` how far below the water's edge.
static float mistLies(float2 uv, float d, MistSky k, texture2d<float> cloud) {
    float m = mistTile(cloud, float2(uv.x * mistWide * 0.80 + k.drift * 0.0330, 0.2 + (d < 0.0 ? d * 3.2 : 0.16 * log2(1.0 + d * 20.0))), 0.0);
    return 0.70 * smoothstep(0.42, 0.78, m) * (d < 0.0 ? exp(-d * d * 1500.0) : exp(-d * 9.0));
}
/// Two ridges far behind the hill, the further one the paler, each standing in fog of its own; cloud goes by before them, so
/// that only stretches of them show. `across` is a pixel, or how far it is blurred.
static float3 mistFar(float2 uv, float3 air, float across, MistSky k, texture2d<float> cloud) {
    for (int i = 0; i < 2; i++) {
        float x = uv.x * mistWide, top = i == 0 ? 0.150 + 0.105 * smoothstep(0.15, 1.25, x) - 0.055 * smoothstep(1.15, 1.75, x) : 0.290 - 0.120 * exp(-pow((x - 0.30) / 0.36, 2.0)) - 0.105 * exp(-pow((x - 1.62) / 0.42, 2.0));
        // (Its woods, as seen from there: crowns, no two alike, and now and then one that stands out.)
        if (uv.y < top - 0.03 || uv.y > top + 0.26) continue;
        float fine = i == 0 ? 1.7 : 1.0, crown = noise1(float2(x * 105.0 * fine, 5.0)), shape = 0.020 * (noise1(float2(x * 5.5, 9.0 + float(i))) - 0.5) + 0.0085 * (noise1(float2(x * 21.0, 3.0)) - 0.5);
        top += shape - (0.0046 * crown * crown + 0.0022 * noise1(float2(x * 260.0 * fine, 2.0))) / fine;
        float down = uv.y - top; if (down < -0.02 || down > 0.24) continue;
        float n = mistTile(cloud, float2(x, uv.y) * float2(0.46, 1.10) * (i == 0 ? 1.3 : 1.0) - float2(k.drift * (i == 0 ? 0.008 : 0.014), 0.0) + float2(0.31, 0.17) * float(i + 1), 0.0);
        float there = smoothstep(-across, across, down) * smoothstep(0.60, 0.34, n + 0.10 * noise1(float2(x * 3.0, 20.0))) * exp(-down * (i == 0 ? 20.0 : 13.0));
        air = mix(air, air * 0.26 + k.low * 0.20, there * (i == 0 ? 0.40 : 0.66));
    }
    return air;
}
/// All that stands and drifts above the water, at `uv`; `soft` is how far it is blurred up and down (it is, in the water).
static float3 mistScene(float2 uv, float soft, U u, Stops stops, S s, MistSky k, MIST) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(16)), whole(filter::nearest, address::clamp_to_edge);
    float2 q = float2(uv.x * mistWide, uv.y); float T = k.drift;
    // Two depths of cloud, the nearer finer and faster, and both sinking a little as they come over the hill.
    float a = mistTile(cloud, q * float2(0.42, 0.80) - float2(T * 0.0125, T * 0.0040), 0.0), a2 = mistTile(cloud, q * float2(0.42, 0.80) - float2(T * 0.0125 + 0.012, T * 0.0040 - 0.050), 1.0);
    float b = mistTile(cloud, q * float2(0.95, 1.75) - float2(T * 0.0360, T * 0.0105) + float2(0.37, 0.61), 0.0);
    float heap = clamp(0.5 + 1.25 * (0.42 * a + 0.58 * b - 0.5) + 1.7 * (a - a2), 0.02, 1.4), high = (mistShore - uv.y) / mistTall;
    float3 open = mistAir(uv, heap, a, k, s), air = open; float across = max(1.6 / (u.size.y * u.pixelScale.y), 0.5 * soft);
    if (high > 1.0) return mistFar(uv, open, across, k, cloud);
    float2 at = float2(uv.x, 1.0 - high), dx = float2(mistFit(u) / (mistWide * tall(u)), 0.0), dy = float2(0.0, max(dx.x * mistWide, soft) / mistTall); gradient2d fall(dx, dy);
    constexpr sampler even(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float far_ = depth.sample(even, at, fall).r, fog = far_ * far_ * 2.7;
    if (far_ > 0.985) return mistFar(uv, open, across, k, cloud);
    // By day; then what is left of it at this hour: the red goes first, and white walls stay longest.
    float3 day = pow(hill.sample(fine, at, fall).rgb, float3(2.2)); float grey = dot(day, float3(0.18, 0.60, 0.22));
    float3 c = mix(float3(grey), day, 0.55) * (k.low * 1.75 + 0.16 * k.two * k.swell) * (0.62 + 0.55 * smoothstep(0.02, 0.45, grey));
    // The lamps: the rooms behind the glass, the sills and rails they fall on, and the lamps on the road's posts.
    float3 rooms = 0.0, lit = lamps.sample(fine, at, fall).rgb; lit *= lit;
    if (lit.x + lit.y + lit.z > 0.0006) {
        float2 id = floor(owners.sample(whole, at).rg * 255.0 + 0.5); if (id.x > 0.5) {
            // (From a lamp behind an amber shade to a kitchen's white; what lights a room most is nearly white in a picture, its corners are amber.)
            float level_ = mistLight(id.x, id.y > 250.0, u, s, k.rest), tone = id.y / 200.0; float3 warm = mix(float3(1.0, 0.345, 0.060), float3(1.0, 0.585, 0.275), smoothstep(0.0, 0.75, tone)); warm = mix(warm, float3(1.0, 0.77, 0.52), smoothstep(0.80, 1.0, tone)); if (id.y > 250.0) warm = float3(0.50, 0.70, 1.0);
            // (A lamp is far brighter than a picture can show: in the water, drawn out, that comes to light.)
            rooms = warm * level_ * (lit.x * 2.8 * (1.0 + min(60.0 * soft, 2.0)) + (lit.y * 0.60 + lit.z * 0.9) * mix(float3(grey), day, 0.7));
        }
    }
    // Fog lies between the rows of houses and trees, each bank behind one row and before the next: thickest right over what
    // hides its foot, thin above that. They drift past each other, the near ones faster, and are never quite closed.
    float3 place = rows.sample(even, at, fall).rgb; float row = place.r * 5.3125, lies = 0.045 * row + 0.05 * max(0.0, row - 2.0), bright = 0.0;
    for (int j = max(1, int(row - (soft > 0.0 ? -0.25 : 0.75))); j < 6; j++) {
        float e = float(j), there = smoothstep(e - 0.75, e - 0.25, row); if (there <= 0.0) break;
        float n = mistTile(cloud, q * float2(0.50, 1.70) * (0.70 + 0.22 * e) - float2(T * 0.052 / (0.7 + 0.45 * e), T * 0.0030) + float2(0.37, 0.61) * e, 0.0), own = smoothstep(e + 0.75, e + 0.25, row);
        float much = smoothstep(0.34, 0.74, n) * there * mix(0.10, 0.05 + 1.5 * ((j & 1) ? place.g : place.b), own) * (0.45 + 0.15 * e); lies += much; bright += much * n;
    }
    bright = lies > 0.001 ? bright / lies : 0.0;
    c = mix(open * (0.30 + 1.25 * bright) / (0.16 + 1.55 * heap) * mix(0.55, 1.0, saturate(row / 5.0)), c, exp(-lies)) + rooms * exp(-1.6 * lies);
    // (The lamps go sooner than the walls do: else a pane would hang in the fog with no house round it.)
    // The cloud before it: none before the near trees, and up the slope more and more, down to a ragged edge that comes and goes.
    float back = smoothstep(0.16, 0.46, far_), base = 0.70 + 0.55 * (a - 0.5), thick = fog * (0.25 + 1.6 * a) + 5.0 * smoothstep(0.72, 0.95, far_) + back * (3.4 * smoothstep(base, base + 0.30, high + 0.42 * (b - 0.5)) + 0.55 * smoothstep(0.50, 0.85, b));
    if (thick > 0.02) air = mistFar(uv, open, across, k, cloud);
    c = mix(air, c, exp(-thick));
    // Thin mist at the foot of the trees, going the other way.
    return mix(c, (k.two * k.swell + k.low) * 0.62, mistLies(uv, uv.y - mistShore, k, cloud));
}
/// Now and then a few birds cross far off, low over the water, one behind the other: how dark this place is by them (x) and by
/// what the lake shows of them (y). `px` is a pixel.
static float2 mistBirds(float2 uv, float d, float t, float px) {
    float turn = floor(t / 47.0), age = t - turn * 47.0, h = hash1(float2(turn, 5.0)); if (d < -0.012 || d > 0.050 || age > 17.0) return 0.0;
    float way = h > 0.5 ? 1.0 : -1.0, head = way > 0.0 ? -0.04 + age * 0.070 : 1.04 - age * 0.070, behind = (head - uv.x) * way; if (behind < -0.01 || behind > 0.15) return 0.0;
    float2 dark = 0.0; int many = 3 + int(h * 37.0) % 4; float back = 0.0;
    for (int i = 0; i < many; i++) { float2 g = hash2(float2(float(i), turn + 3.0)); float size = 0.0052 * (0.84 + 0.32 * g.y), own = float(i) * 2.4 + g.x * 5.0;
        // (Some strokes of the wings, then a glide.)
        float rests = smoothstep(-0.3, 0.3, sin(t * 0.9 + own)), flap = sin(t * (14.0 + 2.0 * g.x) + own) * rests + 0.22 * (1.0 - rests), over = 0.0105 + 0.0035 * g.y + 0.0016 * sin(t * 0.7 + own), foot = 0.026 + 0.004 * g.x;
        float2 at = float2((behind - back - 0.004 * sin(t * 0.31 + own)) * mistWide, 0.0) / size; back += 0.013 + 0.017 * g.x;
        for (int j = 0; j < 2; j++) { float2 v = float2(at.x, (j == 0 ? foot - over - d : d - foot - over) / size); if (abs(v.x) > 1.4 || abs(v.y) > 1.4) continue;
            float soft = px / size + (j == 0 ? 0.0 : 0.25), body = length(v * float2(1.5, 7.0)) - 1.0; body /= 5.0;
            // The near wing, from the shoulder out and a little back.
            float up = v.y * sign(flap), reach = abs(flap) * 0.95 + 0.05, along = clamp(up / reach, 0.0, 1.0), wing = max(abs(v.x - 0.05 - 0.38 * along * along) - 0.24 * (1.0 - along * 0.85), max(-up - 0.05, up - reach));
            dark[j] = max(dark[j], smoothstep(soft, -soft * 0.3, min(body, wing))); } }
    return dark;
}
fragment half4 wlMistyLakeBackground(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> hill [[texture(0)]], texture2d<float> depth [[texture(1)]], texture2d<float> lamps [[texture(2)]], texture2d<float> owners [[texture(3)]], texture2d<float> cloud [[texture(4)]], texture2d<float> ripple [[texture(5)]], texture2d<float> rows [[texture(6)]]) {
    // As wide as the screen; a taller one has more cloud and more water, as far as 4 to 3. Past that the sides go:
    // the lake has no more to show.
    float2 p = at2(in.position, u) * mistFit(u), uv = float2(p.x / mistWide + 0.5, 0.5 - p.y); float t = u.time;
    MistSky k; k.rest = s.state.y; k.drift = 1.32 * t + 0.20 * u.flow; k.swell = mix(0.40 + 0.95 * s.bass + 0.75 * s.kick, 0.95 + 0.12 * sin(t * 0.3), k.rest); k.voice = mix(2.3 * s.vocal, 0.22 + 0.12 * sin(t * 0.23), k.rest);
    k.low = float3(0.030, 0.050, 0.098); k.one = album(stops, 0.0, 0.52) * 0.36; k.two = album(stops, 1.7, 0.54) * 0.33; k.three = album(stops, 3.4, 0.51) * 0.37; k.inside = mix(album(stops, 1.7, 0.74), float3(1.0, 0.86, 0.74), 0.25) * 0.34;
    // (An album without colour has the hour's own: blue, and a little rose where the sun went.)
    float colour = 0.0; for (int j = 0; j < 5; j++) colour = max(colour, length(stops[j].yz)); float plain = smoothstep(0.060, 0.020, colour);
    k.one = mix(k.one, float3(0.040, 0.070, 0.165), plain); k.two = mix(k.two, float3(0.135, 0.070, 0.115), plain); k.three = mix(k.three, float3(0.036, 0.092, 0.140), plain); k.inside = mix(k.inside, float3(0.27, 0.17, 0.19), plain);
    float d = uv.y - mistShore;
    if (d < 0.0) return finish(mistScene(uv, 0.0, u, stops, s, k, MISTS) * 1.28, in.position, u);
    // The lake, as a plane under the eye, which is one high: how far off this is, and how far across.
    float far_ = 1.9 / (d + 0.008); float2 on = float2((uv.x - 0.5) * mistWide / (d + 0.008), far_);
    // The ripples you can still tell apart there: longer ones the further off.
    float seen = 0.0036 + 0.030 * d, size = log2(1.9 / (12.0 * seen * far_ * far_)), o = floor(size), f = size - o, sharp = max(0.0, log2(43.0 / (seen * u.size.y * u.pixelScale.y)) - 0.6); float3 wave = 0.0;
    for (int j = 0; j < 3; j++) { float e = exp2(o + float(j)), run = 0.20 * exp2(0.5 * (o + float(j))) * t; float2 r = on * float2(1.0 + 3.0 * exp(-d * 45.0), 1.0) * e;
        wave[j] = mistTile(ripple, r + float2(0.21 * run, run) + (o + float(j)) * 0.37, sharp) + mistTile(ripple, float2(r.x * 0.83 + r.y * 0.24, r.y * 0.9 - r.x * 0.10) + float2(-0.35 * run, 0.72 * run) + 0.5, sharp) - 1.0; }
    float even = 4.4 / sqrt(f * f + (1.0 - f) * (1.0 - f)), lean = mix(wave.x, wave.y, f) * even, tiny = mix(wave.y, wave.z, f) * even;   // about -1 to 1, now and then 2
    // Where the air lies on it and where not, in long patches; and each stretch of it has its part of the sound.
    float deep = log2(d + 0.012), patch = mistTile(cloud, float2(uv.x * 0.55 + k.drift * 0.004, deep * 0.62), 1.0), other = mistTile(cloud, float2(uv.x * 0.8 - k.drift * 0.007 + 0.4, deep * 0.9 + 0.3), 1.0);
    float part = clamp(uv.x * 0.94 + 0.03 + 0.30 * (other - 0.5) + 0.06 * (deep + 3.0), 0.0, 1.0), loud = 0.5 * (bandAt(s, part) + heard(s, 0.07, part)), shiver = crisp(loud) * (1.0 - k.rest);
    float rough = 0.42 + 0.50 * smoothstep(0.42, 0.75, patch) + 1.15 * shiver * smoothstep(0.30, 0.65, other);
    // A gust.
    float gust = 0.0; for (int j = 0; j < 3; j++) { float4 e = s.hits[8 + j]; if (e.x > 1.9 || e.y <= 0.0) continue; float dc = 0.05 + 0.20 * fract(e.w * 5.7), xc = 0.12 + 0.70 * fract(e.w * 11.3) + 0.16 * e.x; float2 g = float2((uv.x - xc) * mistWide / 0.30, log2((d + 0.012) / (dc + 0.012 - 0.018 * e.x)) / 0.55);
        gust = max(gust, e.y * smoothstep(1.15, 0.25, length(g) + 0.9 * (other - 0.5)) * smoothstep(0.0, 0.10, e.x) * smoothstep(1.9, 0.35, e.x)); }
    rough += 2.4 * gust;
    // Rings.
    float ring = 0.0; for (int j = 0; j < 5; j++) { float4 e = s.hits[j]; if (e.x > 2.6 || e.y <= 0.0) continue; float dc = 0.085 + 0.155 * fract(e.w * 3.1 + 0.13), zc = 1.9 / (dc + 0.008); float2 c = float2((0.14 + 0.72 * fract(e.w * 7.7) - 0.5) * mistWide / (dc + 0.008), zc), v = (on - c) / zc; float r = length(v) * (1.0 + 0.055 * lean * exp(-e.x)) + 0.0035 * lean, R = 0.008 + 0.150 * e.x * (1.0 - 0.13 * e.x), w = 0.026 + 0.020 * e.x, x = (r - R) / w; if (abs(x) > 2.8) continue;
        ring += min(1.0, 1.35 * e.y) * (1.0 + 0.9 * exp(-e.x * 5.0)) * cos(x * 8.5) * exp(-x * x * (x > 0.0 ? 5.0 : 0.75)) * (0.45 + 0.55 * abs(v.y) / max(r, 1e-4)) * exp(-e.x * 0.80) * smoothstep(0.0, 0.05, e.x); }
    // Under them a long slow swell, which the bass lifts.
    float swell = 6.0 * (mistTile(ripple, on * float2(0.066, 0.080) + float2(0.021, 0.058) * t, 1.0) - 0.5) * smoothstep(0.06, 0.22, d) * mix(0.35 + 1.1 * s.bass, 0.9, k.rest);
    float bend = (0.010 + 0.05 * d) * swell + lean * rough * (0.0062 + 0.060 * d) * smoothstep(-0.002, 0.012, d) * (1.0 + 0.35 * s.bass) + 0.090 * ring;
    // What the ripples too small to tell apart do: the mirrored is drawn out up and down.
    float2 there = float2(uv.x + 0.022 * d * tiny, mistShore - abs(d + bend));
    float3 c = mistScene(there, 0.009 + 0.055 * d + 0.005 * rough, u, stops, s, k, MISTS);
    // Ruffled water shows no picture but the sky over it, as the breeze does on the far side, in long strips; and a gust, and what shivers.
    float strip = smoothstep(0.0, 0.10, 0.26 + 0.9 * (patch - 0.5) + 0.95 * (other - 0.5) + 0.35 * shiver - abs(log2((d + 0.004) / 0.0115)) * 0.27 + 0.05 * lean);
    float ruffled = saturate(0.64 * strip + 0.32 * shiver * smoothstep(0.34, 0.62, other) * smoothstep(-0.2, 1.3, lean) * smoothstep(0.35, 0.10, d));
    float3 sky = mistAir(float2(uv.x, 0.20), 0.62 + 0.10 * lean, 0.5, k, s) * 0.95; c = mix(c, sky, ruffled);
    // (Under a gust the water is all small steep ripples: one side of each has the bright of the cloud, the other looks down into the lake.)
    float torn = saturate(gust * 1.25 + 0.30 * gust * lean); c = mix(c, mix(c * 0.42, sky * 2.0 + c * 0.25, smoothstep(-0.55, 0.95, tiny + 0.35 * lean)), torn * 0.85);
    // Further down you look into it more than at it.
    float down = clamp(0.525 * d + 0.95 * bend * smoothstep(0.03, 0.20, d), 0.0, 1.0), mirror = 0.02 + 0.98 * pow(1.0 - down, 5.0); c = mix(k.low * 0.16, c, mirror);
    // Hats: a ripple here and there turns to the light, a fleck of it.
    float down_ = deep * 11.0, line = floor(down_), across = uv.x * 30.0 / (0.30 + 1.6 * exp2((line + 0.5) / 11.0)); float2 of = float2(floor(across), line); float own = hash1(of), spark = glint(s, own, 0.13) * smoothstep(0.40, 0.62, mistTile(cloud, float2(uv.x * 1.1 + 0.017 * floor(t * 0.7), deep * 0.5 + 0.6), 1.0));
    if (spark > 0.0) { float2 h = hash2(of + 9.0), in_ = (float2(across, down_) - of - 0.5 - 0.62 * (h - 0.5)) / float2(0.12 + 0.20 * h.y * h.y, 0.040 + 0.035 * h.x); c += (k.inside * 2.6 + 0.05) * spark * (0.25 + 1.3 * h.x * h.x) * exp(-dot(in_, in_)); }
    // (A ring's near side looks up at the bright of the cloud, its far side down into the lake.)
    ring *= smoothstep(-1.6, 0.9, tiny + 0.6 * lean); c = ring > 0.0 ? mix(c, sky, min(0.85, 1.8 * ring)) : c * max(0.25, 1.0 + 1.9 * ring);
    // The mist that lies on it, and who flies there.
    float2 birds = mistBirds(uv + float2(0.0, 0.0008 * lean), d, t, mistFit(u) / tall(u)); c *= 1.0 - 0.45 * birds.y;
    c = mix(c, (k.two * k.swell + k.low) * 0.62, mistLies(uv, d, k, cloud)); c = mix(c, k.low * 0.20, 0.88 * birds.x);
    return finish(c * 1.28, in.position, u);
}

// --------------------------------------------------------------- moonlit sea
// ================================================== Moonlit Sea
// The open sea at night under a hidden moon, from one photograph (Tools/moonlit-sea.swift). Its picture says how
// readily each place of the water catches the moon; how much of the water is lit there is decided here, so a
// glint grows out of its brightest point and shrinks back into it, in the shape it has in the photograph. The
// water itself comes towards the shore, as far as its distance says, and swells of eight lengths run through
// it, each as fast as its length lets it: they lift the picture, and the faces turned to the moon light up.

/// The horizon, in shares of the picture's height, and the eye: `seaFar` metres times what a metre is at one metre.
constant float seaLine = 0.2199, seaFocal = 1.6, seaHigh = 8.0, seaFar = 12.8, seaWide = 16.0 / 9.0, seaDeep = 1.0702, seaMoon = 0.30;
/// Length (metres), which way it runs (from straight at us, to the right), how steep, and how much of it is the bass's (1) or the middle's (0).
constant float4 seaWaves[8] = { float4(27.0, 0.60, 0.050, 1.0), float4(17.5, 0.22, 0.050, 1.0), float4(11.0, 0.92, 0.045, 0.7), float4(7.3, 0.40, 0.050, 0.3), float4(5.1, -0.25, 0.045, 0.0), float4(3.7, 0.66, 0.044, 0.0), float4(2.6, 0.15, 0.050, 0.0), float4(1.9, -0.48, 0.034, 0.0) };
/// One of the album's colours as light on water, a little fuller than on the cover: thin glints wash out.
static float3 seaHue(Stops stops, float t, float light) { float3 c = album(stops, t, light); float grey = dot(c, float3(0.2126, 0.7152, 0.0722)); return max(0.0, mix(float3(grey), c, 1.45)); }
/// (The horizon stays where it is on a wide screen too: what does not fit goes at the foot.)
static float2 seaAt(float2 p, U u) { float fit = max(u.size.x / u.size.y / seaWide, 1.0); return float2(p.x / seaWide / fit + 0.5, seaLine + (0.5 - p.y - seaLine) / fit); }
/// From the picture to the water (metres: across, away) and back.
static float2 seaOut(float x, float v) { float z = seaFar / v; return float2((x - 0.5) * seaWide * z / seaFocal, z); }
static float2 seaBack(float2 w) { return float2(0.5 + w.x * seaFocal / (seaWide * w.y), seaFar / w.y); }

struct SeaSwell { float high, face; };
/// How high the water stands, and how steeply it faces us.
static SeaSwell seaSwell(float2 w, float t, float bass, float mids, float rows) {
    float a = noise1(w * 0.045 + float2(-0.10, 0.16) * t), b = noise1(w * 0.12 + float2(-0.12, 0.22) * t + 40.0); SeaSwell o = { 0.0, 0.0 };
    // (A row of the picture is this many metres deep here: waves too short for it are left out.)
    float row = w.y * w.y / (seaFar * rows);
    for (int k = 0; k < 8; k++) {
        float4 q = seaWaves[k]; float n = 6.2831853 / q.x, c = cos(q.y), seen_ = smoothstep(3.0, 14.0, q.x / (row * c)); if (seen_ <= 0.0) continue;
        float2 way = float2(sin(q.y), -c); float steep = q.z * seen_ * mix(mids, bass, q.w) * (0.35 + 1.3 * ((k & 1) ? a : b));
        float ph = n * dot(w, way) - sqrt(9.81 * n) * t + (k < 3 ? 2.0 * a : 3.0 * b) + float(k) * 2.4, up = sin(ph);
        // (Crests are sharper than troughs.)
        o.high += steep / n / (1.0 + 0.8 * steep * w.y) * (up + 0.18 * (1.0 - 2.0 * cos(ph) * cos(ph))); o.face += steep * way.y * cos(ph) * (1.0 + 0.7 * up);
    }
    return o;
}

fragment half4 wlMoonlitSeaBackground(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> surface [[texture(0)]], texture2d<float> tone [[texture(1)]], texture2d<float> sky [[texture(2)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, s_address::mirrored_repeat, t_address::clamp_to_edge), plain(filter::linear, address::clamp_to_edge);
    float2 uv = seaAt(at2(in.position, u), u); float t = 0.72 * u.time + 0.35 * u.flow, idle = s.state.y, rows = tall(u);
    float v = uv.y - seaLine; float3 c;
    float3 hueA = seaHue(stops, 0.3 + 0.03 * u.time, 0.68), hueB = seaHue(stops, 1.6 + 0.03 * u.time, 0.70), hueC = seaHue(stops, 2.9 + 0.03 * u.time, 0.67);
    float3 dyes = mix(mix(hueA, hueB, smoothstep(0.05, 0.42, uv.x)), hueC, smoothstep(0.45, 0.95, uv.x)); float moonlit = 0.50 + 0.45 * s.pad + 0.65 * sungNow(s) + 0.35 * idle, behind = (uv.x - seaMoon) / (0.30 + 0.10 * sungNow(s));
    if (v < 0.0) {
        // ---- The sky: its clouds go over slowly, the high ones faster, lit from behind where the moon is.
        float up = max(0.0, -v), cloud = 0.0;
        for (int k = 0; k < 2; k++) { float f = u.time / 70.0 + 0.5 * float(k), n = floor(f); f -= n; float2 at = float2(uv.x * 0.86 + 0.07 + 0.37 * fract(n * 0.618 + 0.5 * float(k)) - (f - 0.5) * (0.05 + 0.9 * up), 0.90 - up / seaLine * 0.88); cloud += sky.sample(fine, at).r * (0.5 - 0.5 * cos(6.2831853 * f)); }
        float back = exp(-behind * behind) * exp(-up * 6.0), low = exp(-up * 14.0);
        c = float3(0.0035, 0.0125, 0.036) * (0.30 + 1.5 * cloud) + dyes * pow(cloud, 2.2) * (0.040 + 0.40 * back + 0.06 * low) * moonlit;
        return finish(c, in.position, u);
    }
    // ---- The water: first how the swell stands here.
    float2 w = seaOut(uv.x, v); float mids = mix(0.55 + 1.5 * crisp(bandAt(s, 0.35)) + 0.7 * crisp(bandAt(s, 0.5)), 0.95, idle), bass = mix(0.65 + 1.5 * lowNow(s), 1.0, idle);
    SeaSwell sw = seaSwell(w, t, bass, mids, rows); float crest = 0.0, trough = 0.0;
    // A kick sends a swell of its own: bent, broken, and wider as it comes nearer.
    for (int k = 0; k < 8; k++) {
        float4 e = s.hits[k]; if (e.x > 3.4 || e.y <= 0.0) continue; float own = fract(e.w * 13.7), from = mix(31.0, 39.0, own) - 10.0 * e.x, wide = 1.0 + 0.045 * w.y;
        float d = (w.y + (own - 0.35) * 0.5 * w.x + 5.0 * (noise1(float2(w.x * 0.10 + own * 50.0, e.x * 0.4)) - 0.5) - from) / wide; if (abs(d) > 3.0) continue;
        float there = e.y * smoothstep(0.0, 0.22, e.x) * (exp(-e.x * 0.55) + 0.7 * exp(-e.x * 5.0)) * smoothstep(13.0, 20.0, w.y) * smoothstep(0.05, 0.42, noise1(float2(w.x * 0.22 + own * 90.0, 3.0 + e.x * 0.7))), hump = exp(-d * d);
        sw.high += 2.3 * wide / w.y * there * hump; crest += there * exp(-(d + 0.30) * (d + 0.30) * 3.2); trough += there * exp(-(d - 1.25) * (d - 1.25) * 1.6);
    }
    // A snare is a gust: it roughens a patch, and runs over the water.
    float gust = 0.0;
    for (int k = 8; k < 16; k++) {
        float4 e = s.hits[k]; if (e.x > 1.5 || e.y <= 0.0) continue; float a = fract(e.w * 17.3), b = fract(e.w * 7.9), side = b < 0.5 ? 1.0 : -1.0, z = mix(19.0, 34.0, a);
        float2 at = float2((mix(-0.30, 0.30, fract(e.w * 31.0)) * seaWide / seaFocal) * z + side * (12.0 * e.x - 6.0), z - 3.0 * e.x), d = (w - at) / float2(0.22 * z, 0.16 * z);
        gust = max(gust, e.y * smoothstep(0.0, 0.16, e.x) * smoothstep(1.5, 0.5, e.x) * smoothstep(1.0, 0.25, length(d) + 0.7 * (noise1(w * 0.5 + 20.0 * a) - 0.5)));
    }
    float v0 = v * (1.0 + clamp(sw.high / seaHigh, -0.3, 0.3) / (1.0 + w.y * w.y / 3600.0)); float2 at = seaOut(uv.x, v0);
    // ---- What the photograph has of light and dark here.
    float2 q = float2(uv.x, clamp(v0 / seaDeep, 0.0, 1.0)); float th = 96.0, y = clamp(q.y * th, 1.6, th - 0.5) / (3.0 * th);
    float3 dark = pow(tone.sample(plain, float2(q.x, y)).rgb, 2.2), bright = pow(tone.sample(plain, float2(q.x, y + 1.0 / 3.0)).rgb, 2.2), kind = tone.sample(plain, float2(q.x, y + 2.0 / 3.0)).rgb;
    // ---- How much of the water is lit: the moon's path, the swell's faces, and each part of the sound in its own stretch of it.
    float bend = noise1(at * float2(0.16, 0.10) + float2(0.0, 0.25 * t)) - 0.5, x = clamp(uv.x + 0.10 * bend, 0.0, 1.0), ago = 0.30 * v / (1.0 - seaLine);
    float now = heard(s, ago, 0.03 + 0.90 * x), bed = 0.5 * (heard(s, ago + 0.20, 0.03 + 0.90 * x) + heard(s, ago + 0.45, 0.03 + 0.90 * x)), band = mix(0.75 * crisp(now) + 2.0 * max(0.0, now - 0.94 * bed), 0.42, idle);
    float d = (uv.x + 0.06 * bend - seaMoon) / (0.17 + 0.24 * mix(sungNow(s), 0.35, idle)), path = exp(-d * d), much = kind.x * (0.24 + (0.26 + 0.62 * mix(sungNow(s), 0.25, idle)) * path + 0.95 * band * (0.45 + 0.55 * path)) + 0.10 * band;
    much = much * exp(clamp(11.0 * sw.face, -1.6, 1.1) - 2.2 * min(trough, 1.0)) + 1.5 * crest * (0.50 + 0.50 * path) + 1.0 * gust * (0.65 + 0.35 * path);
    // (A cloud's shadow lies on the middle of the water, where the words are.)
    float shade = exp(-pow((uv.x - 0.50) / 0.36, 2.0) - pow((uv.y - 0.50) / 0.17, 2.0)); much = min(much, 0.48 + 0.24 * min(1.0, crest + gust)) * (1.0 - 0.45 * shade);
    // ---- The water comes towards us; three of its pictures take turns, each a stretch further on.
    float lit_ = 0.0, core = 0.0, body = 0.0, spark = 0.0, soft = clamp(0.95 * kind.y, 0.26, 0.50), turn = 0.50 * noise1(at * 0.040 + 7.0); float2 way = float2(0.45, -0.89) * 1.55; const float lasts = 4.2;
    float fast = surface.sample(fine, float2(q.x + 0.37 + 0.011 * t, q.y * 0.95 + 0.004 * sin(t * 0.7)), level(0.0)).r - 0.5;
    // (Close by a glint is itself made of many: the same picture once more, twice as fine and on its own way.)
    float near = smoothstep(0.12, 0.40, v), fine2 = surface.sample(fine, float2(q.x * 2.0 + 0.11 - 0.017 * t, 0.36 + 0.60 * abs(fract(q.y * 1.67 + 0.003 * t) * 2.0 - 1.0)), level(0.0)).r;
    for (int k = 0; k < 3; k++) {
        float f = t / lasts + float(k) / 3.0 + turn, n = floor(f); f -= n; float take = 0.5 - 0.5 * cos(6.2831853 * f); if (take < 0.01) continue;
        float2 from = seaBack(at - way * (f - 0.5) * lasts); from.x += 0.30 * (fract(n * 0.618 + 0.21 * float(k)) - 0.5) * smoothstep(0.0, 0.2, v);
        float2 tex = float2(from.x, min(from.y / seaDeep, 0.985)); float g = surface.sample(fine, tex, level(0.0)).r, score = g + (0.34 + 0.5 * gust) * fast + 0.42 * near * (fine2 - 0.5);
        float part = 0.92 * much * (0.10 + 0.90 * take), edge = 1.0 - part, here = smoothstep(edge - 0.35 * soft, edge + soft, score) * smoothstep(0.0, 0.30, take);
        lit_ = 1.0 - (1.0 - lit_) * (1.0 - here); core = max(core, here * smoothstep(0.62, 1.0, g) * mix(1.0, smoothstep(0.25, 0.85, fine2), near)); body += take * g / 1.5;
        // (A hi-hat's spark is one glint: the brightest of the water near a place of its own, here and there.)
        float2 cell = float2(tex.x * 64.0, log(from.y) * 26.0) + n * float2(0.37, 0.71), own = hash2(floor(cell) + n * 7.0 + float(k) * 31.0); float off = length((fract(cell) - 0.3 - 0.4 * own) * float2(1.0, 1.25));
        float lights = glint(s, own.x, 0.11), size = 0.10 + 0.20 * min(1.0, 1.6 * lights);
        spark = max(spark, min(1.0, 3.0 * lights) * smoothstep(size, 0.4 * size, off) * smoothstep(0.55, 0.90, g + 0.25 * smoothstep(0.16, 0.0, off)) * smoothstep(0.2, 0.6, take));
    }
    // (Right under the horizon there is only haze.)
    float haze = smoothstep(0.004, 0.024, v); body = mix(0.42, body, haze); lit_ *= haze;
    // ---- Its colours: the water keeps the photograph's blue black, about half of the light is the album's.
    float zone = uv.x + 0.22 * bend, mine = 0.22 + 0.74 * smoothstep(0.30, 0.62, 0.5 + 0.8 * fast + 0.5 * (noise1(at * float2(0.5, 0.3) + float2(11.0, 0.12 * t)) - 0.45));
    // (The moon's own light is not one white either: cooler here, warmer there.)
    float3 silver = mix(float3(0.76, 0.92, 1.12), float3(1.06, 0.93, 0.78), smoothstep(0.35, 0.65, noise1(at * float2(0.22, 0.10) + float2(3.0, 0.05 * t))));
    float3 dye = mix(mix(hueA, hueB, smoothstep(0.05, 0.42, zone)), hueC, smoothstep(0.45, 0.90, zone)), moon = bright * mix(silver, dye * 2.3, mine * (1.0 - 0.75 * core));
    float grey = dot(dark, float3(0.25, 0.6, 0.15)); dark = mix(dark, grey * float3(0.45, 0.95, 1.9), 0.6) * mix(0.44, 0.19, smoothstep(0.02, 0.10, grey));
    c = dark * (0.22 + 1.7 * body * body + 0.35 * body) * clamp(1.0 - 2.2 * sw.face, 0.5, 1.6) * (1.0 + 0.8 * crest) + float3(0.0012, 0.0042, 0.0105); c += dark * dye * 0.5 * path;
    float power = 0.50 + 0.50 * band + 0.65 * sungNow(s) * path + 1.4 * crest + 1.1 * gust; c = mix(c, moon * min(power, 2.1) * (0.42 + 1.75 * core) * (1.0 - 0.35 * shade) * (1.0 - 0.28 * smoothstep(0.45, 0.78, v)), lit_); c = mix(c, bright * float3(1.45, 1.60, 1.75), spark);
    // (Far out the water lies flat to the eye and shows the sky over the horizon.)
    c += (float3(0.0035, 0.0125, 0.036) * 0.8 + dyes * (0.010 + 0.055 * exp(-behind * behind)) * moonlit) * exp(-v * 30.0) * (0.55 + 0.45 * body) * smoothstep(-0.004, 0.012, v);
    return finish(c, in.position, u);
}

// ----------------------------------------------------------------- promenade
// ================================================== Promenade
// An avenue of plane trees at night after rain, from one photograph parted in
// two (Tools/promenade.swift): the avenue with its lamps out, and their light
// alone, in the air and on the wet stone. Everything lit is that light, more
// or less of it. The strings of bulbs are the spectrum, low notes in the
// middle and high ones at the sides, and each string further down is a moment
// earlier, so a sound runs away from you down the avenue. A kick goes down
// the lanterns pair by pair, with the trunks beside them; the voice is in the
// crowns of the trees and the two white lamps at the end; a snare is a few
// last drops, whose rings are seen in what the stone mirrors; hats glint in
// its joints. What the stone shows is always its own lamp's.

/// Where the avenue runs to, in the picture, which is 1500 wide here.
constant float2 promEnd = float2(754.5, 625.8);
constant float2 promSize = float2(1500.0, 973.8);
/// How near a place is (1 at the first pair of lanterns, less further off), `d` from where the avenue
/// ends: the stone, the trees at both sides, which lean in over it, and what is above.
static float promNear(float2 d) {
    float side = abs(d.x), up = max(0.0, -d.y), lean = 600.0 - 270.0 * smoothstep(0.6, 2.6, up / max(side, 1.0));
    return max(max(d.y / 101.0, side / lean), max(up / 640.0, 0.10));
}
/// The kick on its way down the avenue: how much of it is at `away` (1 the first pair) now.
static float promKick(S s, float away) {
    float v = 0.0; for (int k = 0; k < 5; k++) { float4 e = s.hits[k]; if (e.y <= 0.0 || e.x > 2.2) continue; float t = e.x - 0.11 * (away - 1.0); v = max(v, e.y * smoothstep(-0.02, 0.07, t) * exp(-max(0.0, t - 0.05) * 3.4)); }
    return v;
}
/// How brightly the lanterns burn there.
static float promLantern(S s, U u, float away, float side) {
    float own = noise1(float2(away * 2.3 + 5.0, side * 9.0 + 3.0)), low = heard(s, 0.10 * max(0.0, away - 1.0), 0.06);
    return mix(0.26 + 0.34 * low * low + 0.10 * s.bass + 1.55 * promKick(s, away), 0.78 + 0.26 * sin(u.time * (0.55 + 0.25 * own) - away * 1.1 + side), s.state.y) * mix(0.82, 1.16, own);
}
/// And a bulb, `away` down the avenue and `across` it (-1...1).
static float promBulb(S s, U u, float away, float across, float own) {
    float ago = 0.19 * max(0.0, away - 1.2), x = 0.03 + 0.90 * min(1.0, abs(across)), now = heard(s, ago, x), bed = 0.5 * (heard(s, ago + 0.20, x) + heard(s, ago + 0.45, x));
    float2 note = tune(s, ago); float sung = note.y * exp(-pow((abs(across) - (0.05 + 0.85 * note.x)) * 6.5, 2.0));
    float v = 0.07 + 0.36 * crisp(now) + 3.4 * max(0.0, now - 0.93 * bed) + 0.8 * sung * (1.0 - s.state.y);
    return mix(v, 0.80 + 0.42 * sin(u.time * (0.7 + 0.5 * own) - away * 1.6 + own * 7.0), s.state.y) * mix(0.80, 1.15, own);
}
static float3 promPhoto(texture2d<float> t, float2 at, float soft) { constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge); return pow(t.sample(fine, at / promSize, level(soft)).rgb, float3(2.2)); }
static float promGrey(float3 c) { return dot(c, float3(0.25, 0.60, 0.15)); }
/// Its light in another colour, as white in its middle as it was.
static float3 promDye(float3 light, float3 ink, float much, float white) { float v = promGrey(light); return mix(light, mix(ink / max(promGrey(ink), 0.40 * max(ink.r, max(ink.g, ink.b))) * v, light, max(white, smoothstep(0.45, 1.0, v) * 0.75)), much); }

fragment half4 wlPromenadeBackground(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> dark [[texture(0)]], texture2d<float> light [[texture(1)]], texture2d<float> lamps [[texture(2)]]) {
    constexpr sampler whole(filter::nearest, address::clamp_to_edge);
    float2 p = at2(in.position, u); float wide = u.size.x / u.size.y, high = min(1425.0 / wide, 940.0), t = u.time, rest = s.state.y;
    float2 d = float2(p.x, -p.y) * high + float2(750.0, 495.0) - promEnd;
    // You stand in it, never quite still: what is near passes over what is far.
    float near = promNear(d); d -= min(near, 2.3) * float2(11.0 * sin(t * 0.21) + 4.0 * sin(t * 0.47 + 1.0), 2.4 * sin(t * 0.33)); d *= 1.0 - near * (0.011 + 0.011 * sin(t * 0.13));
    near = promNear(d); float away = 1.0 / near, up = max(0.0, -d.y), side = smoothstep(-90.0, 90.0, d.x); float2 at = d + promEnd;
    bool wet = d.y > 22.0 && d.y > 0.166 * abs(d.x) + 3.0;
    float lod = log2(max(1.0, high / (u.size.y * u.pixelScale.y) * 2560.0 / 1500.0));
    float3 c = 0.0; float among = 0.0, crest = 0.0;
    if (!wet) {
        // The trees sway a very little, more at their tips and in gusts that come down the avenue.
        float loose = smoothstep(60.0, 420.0, up) * smoothstep(0.110, 0.030, promGrey(promPhoto(dark, at, 5.0))), gust = 0.35 + 1.0 * noise1(float2(t * 0.35 - away * 0.5, side * 7.0)), turn = 6.0 * noise1(d * 0.008 + side * 9.0);
        float2 sway = float2(sin(t * 1.15 + turn) + 0.5 * sin(t * 2.3 + 2.0 * turn), 0.45 * sin(t * 0.95 + turn * 1.3)) * gust * (0.5 + near) * 3.0 * loose;
        // (The telephone that took it lifted its shadows: they go back down.)
        c = promPhoto(dark, at + sway, lod); { float v = promGrey(c); c *= v / (v + 0.007); }
        // What lights them: the lanterns, from beside the trunks, and the voice, up in the crowns.
        float low = smoothstep(330.0, 40.0, up) * smoothstep(8.0, 60.0, abs(d.x)), crown = smoothstep(70.0, 260.0, up), v = promGrey(c), lamp = promLantern(s, u, max(1.0, away), side);
        float2 note = tune(s, 0.04); float sings = (0.30 * s.vocal + 0.95 * note.y * exp(-pow((log2(away) - 2.2 * note.x) * 1.1, 2.0))) * (1.0 - rest);
        float idle = rest * (0.16 + 0.22 * sin(t * 0.5 - away * 1.2 + side * 1.7));
        c *= 0.24 + low * 0.62 * lamp * float3(1.12, 1.0, 0.80) + 0.22 * crown;
        c += mix(c * 1.2, v * 1.9 * vivid(album(stops, 0.30 * min(away, 3.6) + 0.8 * side + u.flow * 0.04, 0.70)), 0.58) * crown * smoothstep(0.002, 0.012, v) * (0.04 + 2.7 * sings + idle);
    }
    bool any_ = up < 236.0;      // (Nothing hangs higher than that.)
    float4 who = any_ ? lamps.sample(whole, at / promSize) : float4(0.0); float depth = who.r * 255.0; bool last = depth > 254.5, head = depth > 253.5 && !last; float2 swing = 0.0;
    if (!wet && any_) { float z = depth * 0.0484; swing = float2(sin(t * 1.3 + z * 2.7) + 0.4 * sin(t * 2.9 + who.g * 9.0), 0.5 * sin(t * 1.9 + z * 4.0 + who.g * 5.0)) * (last || head ? 0.0 : 1.5 / max(1.0, z)); }
    float3 shine = any_ ? promPhoto(light, at + swing, lod) : float3(0.0);
    float2 g = float2(d.x / max(d.y, 1.0) * 1.586, 1717.0 / max(d.y, 1.0) * 0.01);      // the stone, in metres: across, and away
    if (wet) {
        c = promPhoto(dark, at, lod); float z = 101.0 / d.y, lamp = promKick(s, max(0.6, z)); float haze = heard(s, 0.19 * max(0.0, min(6.5, 222.0 / d.y) - 1.2), 0.03 + 0.90 * min(1.0, abs(d.x) * 0.34 / d.y)); c *= 0.20 + 0.34 * haze * haze + 0.34 * lamp + 0.36 * rest;
        // The stone stays where it is; the light on it does not: the wind goes over the water that lies on it, and the last drops fall.
        float2 bend = (float2(noise1(float2(g.x * 2.6 + t * 0.5, g.y * 100.0 * 0.55 - t * 1.3)), noise1(float2(g.x * 1.9 - t * 0.4 + 30.0, g.y * 100.0 * 0.42 - t * 1.1))) - 0.5) * float2(0.7, 2.6); 
        bend *= 0.55 + 1.1 * noise1(float2(g.x * 0.35 + t * 0.25, g.y * 9.0 - t * 0.5)) + 1.1 * s.snare;
        float ring = 0.0;
        for (int k = 8; k < 11; k++) { float4 e = s.hits[k]; if (e.x > 1.7 || e.y <= 0.0) continue;
            for (int n = 0; n < 3; n++) { float2 h = hash2(float2(e.w * 91.0 + float(n) * 3.7, float(n) + 2.0)); float age = e.x - 0.10 * float(n) * h.x; if (age < 0.0) continue;
                float down = mix(75.0, 268.0, sqrt((float(n) + h.y) / 3.0)); float2 o = float2(g.x - (h.x - 0.5) * 9.0, (g.y - 17.17 / down) * 100.0); float r = length(o), front = 0.04 + (0.42 + 0.26 * h.y) * age * (1.0 - 0.18 * age); if (r > front + 0.25) continue;
                // Two crests, the second a little way behind the first.
                float w = 0.050 + 0.035 * age, q = (r - front) / w, q2 = (r - front * 0.62) / w, one = (cos(q * 2.2) * exp(-q * q * 0.7) + 0.7 * cos(q2 * 2.2) * exp(-q2 * q2 * 0.7)) * e.y * smoothstep(1.7, 0.5, age) * exp(-age * 0.7) * (0.8 + 0.6 * h.y); ring += one; bend += o / max(r, 0.02) * one * float2(0.4, 2.4); } }
        ring *= 1.8;
        float2 by = bend * float2(5.0, 9.0) * (0.35 + d.y / 101.0); float soft = 2.6; float3 here = promPhoto(light, at, soft + 0.4), there = promPhoto(light, at + by, soft);
        float3 much = clamp((there + 0.004) / (here + 0.004), 0.25, 2.6); // (Where a ring goes the water hides the grain of the stone; its near side throws the lamps back, and the hollow behind it nothing.)
        crest = min(1.6, max(0.0, ring)); float hollow = min(1.0, max(0.0, -ring) * 1.8); shine = mix(shine * much, there, min(1.0, crest)) * (1.0 - 0.85 * hollow) + there * 3.2 * crest;
        among = smoothstep(0.05, 0.25, (here.r - here.b) / max(here.r, 1e-3));      // in a lantern's streak, whose middle is nearly white
        // A hat glints in the joints and the grain of it, here and there.
        float2 cell = floor(float2(g.x * 2.2, g.y * 100.0 * 1.3)); float own = hash1(cell), hat = glint(s, own, 0.30); if (hat > 0.01) { float3 sharp = promPhoto(light, at, lod); shine += max(0.0, sharp - here * 0.9) * hat * 14.0 + there * hat * 0.8; }
    }
    float v = max(shine.r, max(shine.g, shine.b));
    if (v > 0.0015) {
        // The yellow is the lanterns', wherever it is: theirs is the pair that stands over it.
        float yellow = !wet ? (head ? 1.0 : 0.0) : max(smoothstep(0.16, 0.50, (shine.r - shine.b) / max(shine.r, 1e-3)), among * smoothstep(0.35, 0.75, v)), pair = clamp(548.0 / max(60.0, abs(d.x)), 0.9, 6.5), a, b, own;
        float burn = promLantern(s, u, pair, side); float3 warm = shine * burn; if (wet) warm.b = min(warm.b, 0.42 * warm.g);
        // (Down on the stone it is a calmer amber than the camera made it, and leans a little towards the album.)
        if (wet) { warm = max(0.0, mix(float3(promGrey(warm)), warm * float3(1.05, 0.84, 1.10), 0.70)) * 0.86; warm *= mix(float3(1.0), album(stops, floor(pair) * 1.3, 0.80) * 1.35, 0.24); }
        // (Turned down, a lantern goes to amber and never grey, and its glass stays the brightest thing about it.)
        if (head) { float glass = smoothstep(0.25, 0.75, v); warm = mix(warm, shine * (0.34 + 1.0 * burn), glass) * mix(float3(1.0, 0.66, 0.24), float3(1.0, 0.88, 0.60), saturate(burn * 0.75)); }
        // The white the bulbs', and each knows its own.
        float zone = wet ? clamp(222.0 / d.y, 0.9, 6.5) : clamp(170.0 / max(20.0, up), 1.2, 6.5); constexpr sampler soft(filter::linear, address::clamp_to_edge); float sure = wet && !last ? lamps.sample(soft, at / promSize).b : who.b, his = wet ? sure : step(0.5, sure); a = mix(zone, depth * 0.0484, his); b = mix(d.x * zone / 653.0, (who.g * 255.0 - 128.0) / 125.0, his); own = fract(depth * 0.3719 + who.g * 255.0 * 0.6180);
        float level = last ? mix(0.18 + 2.1 * s.vocal, 0.85 + 0.25 * sin(t * 0.6 + who.g * 9.0), rest) : promBulb(s, u, a, b, own); float core = wet ? 0.0 : smoothstep(0.30, 0.85, v); float3 cold = shine * (level * mix(0.25 + 0.75 * min(1.0, level), 1.0, wet ? 1.0 : 0.0) + core * (0.26 + 1.6 * level)); if (!wet && !last) cold *= mix(float3(1.10, 0.80, 0.50), float3(1.0), smoothstep(0.05, 0.75, level));      // (Turned down, a bulb goes warm.)
        if (!wet) cold *= smoothstep(0.0, 0.05, v); float dyed = last ? 0.45 : step(own, 0.52) * 0.92; cold = promDye(cold, vivid(album(stops, own * 9.0 + 0.4, 0.74)), dyed * smoothstep(0.0, 0.8, sure), wet ? 0.0 : 0.80 * smoothstep(0.40, 0.85, v));
        c += mix(cold * 1.5, warm * 1.7, yellow);
    }
    // Now and then a leaf lets go: it comes down turning, lit by the lanterns it passes, lies on the stone for a while, and is gone.
    for (int k = 0; k < 7; k++) {
        float f = float(k), h = hash1(float2(f, 5.0)), beat = t / (12.0 + 7.0 * h) + h * 3.0, life = fract(beat); float2 o = hash2(float2(f + 3.0, floor(beat))); float q = hash1(float2(floor(beat), f + 11.0)), z = mix(0.52, 1.9, q * q), fall = min(1.0, life / 0.60);
        float over = 101.0 + mix(330.0, 540.0, o.y), high_ = over * (1.0 - fall), lies = smoothstep(0.985, 1.0, fall), x = (o.x < 0.5 ? -1.0 : 1.0) * mix(90.0, 430.0, fract(o.x * 2.0)) + (30.0 * sin(life * 21.0 + f) + 14.0 * sin(life * 47.0 + o.y * 9.0)) * (1.0 - lies);
        float size = mix(4.0, 6.4, o.y) / z; float2 e = d - float2(x, 101.0 - high_) / z, below = d - float2(x, 101.0 + high_) / z; if (abs(e.x) > size * 1.2) continue; bool shown = abs(e.y) < size * 1.2, mirrored = wet && high_ > 1.0 && abs(below.y) < size * 1.6; if (!shown && !mirrored) continue; if (!shown) e = below;
        float spin = (life * 40.0 * (0.6 + 0.6 * h)) * (1.0 - lies) + o.x * 6.0, tilt = mix(cos(life * 33.0 + f * 2.0), 0.24, lies); e = lies > 0.5 ? float2(e.x, e.y / 0.24) : turn2(e, 0.9 * sin(spin)); if (lies < 0.5) e.x /= max(0.16, abs(tilt)); e = turn2(e, spin * 0.35 + o.y * 5.0) / size;
        // (Five points, the middle one the longest, the edge never even, and folded along its middle.)
        float turn = atan2(e.x, e.y), five = turn * 0.95493, tip = 1.0 - abs(fract(five * 0.5 + 0.5) * 2.0 - 1.0), lobes = (0.36 + 0.64 * pow(tip, 1.3)) * (0.70 + 0.30 * cos(turn)) + 0.05 * sin(turn * 17.0 + f), px = 1.4 / (size * u.size.y * u.pixelScale.y / high), in_ = smoothstep(lobes + px, lobes - px, length(e)) * smoothstep(0.0, 0.02, life) * smoothstep(0.98, 0.80, life); if (in_ <= 0.0) continue;
        float3 leaf = mix(float3(0.17, 0.075, 0.022), float3(0.27, 0.15, 0.04), o.y) * (0.10 + 0.50 * promLantern(s, u, max(1.0, z), x < 0.0 ? 0.0 : 1.0)) * (0.55 + 0.45 * tilt) * (e.x > 0.0 ? 1.25 : 0.70) * (0.75 + 0.5 * noise1(e * 5.0 + f));
        c = shown ? mix(c, leaf, in_) : c * (1.0 - 0.45 * in_); }
    return finish(c * 1.05, in.position, u);
}

// -------------------------------------------------------------- wet crossing
// ------------------------------------------------------------ wet crossing
// A tram crossing at night in the rain, from one photograph (Tools/wet-crossing.swift). Every lamp and signal is a sound
// of its own, and so is what the wet road mirrors of it: a place belongs to a red signal, a green one and a lamp at once,
// by its colour, as the light there does. The signals change one after another, each to the lens above or below it; half
// of the lamps are in the album's colours. The bass runs down the road in ripples, on which the mirrored light sways while
// the stones stay; a kick is in the headlamps, a snare a gust of rain and the brakes, hats are drops landing on the road,
// and the voice lights the tram stops and the street beyond.

/// What is the same all over the picture, worked out once a frame: each lamp's light, two numbers to a word, and the cars.
struct CrossLit { float4 position [[position]]; uint4 a0 [[flat]], a1 [[flat]], a2 [[flat]], a3 [[flat]], a4 [[flat]], a5 [[flat]], a6 [[flat]], a7 [[flat]], a8 [[flat]], a9 [[flat]], b0 [[flat]], b1 [[flat]], b2 [[flat]], b3 [[flat]], b4 [[flat]], b5 [[flat]]; uint4 c0 [[flat]], c1 [[flat]], c2 [[flat]], c3 [[flat]]; };
static uint2 crossPack(float4 v) { return uint2(pack_float_to_unorm2x16(v.xy * 0.25), pack_float_to_unorm2x16(v.zw * 0.25)); }
static float4 crossOpen(uint2 v) { return 4.0 * float4(unpack_unorm2x16_to_float(v.x), unpack_unorm2x16_to_float(v.y)); }
/// How strongly a band stands: up at once, and down over a second, so that the road's light never flickers.
static float crossStand(S s, float x) { float v = 0.0; for (int k = 0; k < 13; k++) { float ago = float(k) * 0.080; v = max(v, leap(s, ago, x) - 0.70 * ago); } return v; }
constant float crossSwap = 26.0;
static float crossOn(float at, float a, float b) { return smoothstep(a, a + 0.10, at) * smoothstep(b, b - 0.10, at); }
/// A signal: how bright its own lens is, the amber one, the other one, and which of them is lit (0, 0.5, 1).
/// Four of them are for the road you stand on, and green while the others are red.
static float4 crossSignal(int id, U u, float level) {
    bool ours = id == 3 || id == 4 || id == 7 || id == 8; float late = ours ? (id == 4 ? 0.0 : id == 8 ? 0.55 : id == 3 ? 1.0 : 1.5) : (id == 1 ? 0.0 : id == 2 ? 0.5 : id == 5 ? 1.0 : 1.4);
    float at = fract((u.flow - late + 6.0) / crossSwap) * crossSwap, own, amber, other;
    // (Its own is what it shows on the photograph: green for ours, red for the others.)
    if (ours) { own = crossOn(at, 0.0, 13.0); amber = crossOn(at, 13.0, 14.6); other = crossOn(at, 14.6, crossSwap); }
    else { other = crossOn(at, 16.2, 22.6); amber = crossOn(at, 22.6, 24.0); own = max(smoothstep(24.0, 24.1, at), smoothstep(16.2, 16.1, at)); }
    return float4(own * level, amber * level, other * level, other > 0.01 ? 1.0 : amber > 0.01 ? 0.5 : 0.0);
}
/// Which lamps are in the album's colours: about half.
static bool crossDyed(int id) { return id == 11 || id == 13 || id == 16 || id == 18 || id == 20 || id == 21 || id == 23 || id == 25 || id == 29 || id == 26; }
/// Places on the photograph, whole (4592 by 3448), to places on the picture.
static float2 crossFull(float x, float y) { return float2(x / 4592.0, (y - 560.0) / 2583.0); }
vertex CrossLit wlWetCrossingVertex(uint v [[vertex_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    CrossLit o; o.position = float4(v == 1 ? 3.0 : -1.0, v == 2 ? 3.0 : -1.0, 0.0, 1.0);
    uint2 e[32]; e[0] = uint2(0); float still = s.state.y;
    for (int id = 1; id < 32; id++) {
        float own = fract(float(id) * 0.7548777), slow = 0.82 + 0.46 * sin(u.time * (0.35 + 0.40 * own) + own * 40.0);
        if (id < 9) {
            // (The three largest have the kick as well, the others the snare: the road plays the beat with them.)
            // From the low notes on the right, where the signals are large, to the high ones far down the road.
            const float bands[9] = { 0.0, 0.30, 0.40, 0.22, 0.14, 0.52, 0.62, 0.70, 0.07 };
            float level = mix(0.30 + 1.25 * crossStand(s, bands[id]) + (id == 4 || id == 8 || id == 3 ? 0.75 * s.kick : 0.50 * s.snare), slow, still); e[id] = crossPack(crossSignal(id, u, level)); continue;
        }
        float level = id == 9 ? 0.45 + 1.3 * s.snare : id == 27 ? 0.40 + 2.0 * s.kick : id == 28 ? 0.38 + 1.9 * s.kick : id == 26 || id == 12 || id == 11 ? 0.28 + 1.45 * smoothstep(0.03, 0.75, s.vocal) : id == 30 ? 0.26 + 1.45 * smoothstep(0.03, 0.75, s.vocal) : id == 31 ? 0.62 + 0.30 * s.info.z + 0.15 * s.kick
            : 0.26 + 1.75 * crossStand(s, 0.05 + 0.90 * fract(float(id) * 0.61803399 + 0.21));
        level = mix(level, id == 31 ? 0.95 : slow, still);
        if (id == 9 || id == 10 || id == 12) { e[id] = crossPack(float4(level, 0.0, 0.0, 0.0)); continue; }
        float3 tone = id == 15 ? float3(1.0, 0.62, 0.30) : id == 26 ? float3(0.90, 0.97, 1.0) : id == 28 ? float3(0.86, 0.95, 1.0) : id == 27 ? float3(1.0, 0.90, 0.76) : float3(1.0, 0.80, 0.62);
        if (crossDyed(id)) { float3 dye = album(stops, id == 13 ? 0.0 : id == 29 ? 2.0 : id == 16 ? 4.0 : id == 11 ? 1.0 : float(id) * 0.77 + 0.3, 0.66); dye *= 1.12 / max(max(dye.x, max(dye.y, dye.z)), 0.05); tone = mix(tone, dye, id == 26 ? 0.55 : 0.92); }
        // (What headlamps throw on the road goes up and down further than they do.)
        e[id] = crossPack(float4(tone * level, id == 27 || id == 28 ? mix(0.36 + 1.45 * s.kick, 1.0, still) : id == 31 ? 1.0 : mix(1.0, level, 0.45)));
    }
    #define PAIR(k) uint4(e[k], e[(k) + 1])
    o.a0 = PAIR(0); o.a1 = PAIR(2); o.a2 = PAIR(4); o.a3 = PAIR(6); o.a4 = PAIR(8); o.a5 = PAIR(10); o.a6 = PAIR(12); o.a7 = PAIR(14); o.a8 = PAIR(16); o.a9 = PAIR(18); o.b0 = PAIR(20); o.b1 = PAIR(22); o.b2 = PAIR(24); o.b3 = PAIR(26); o.b4 = PAIR(28); o.b5 = PAIR(30);
    #undef PAIR
    uint2 car[8];
    for (int i = 0; i < 8; i++) {
        float f = float(i), h = hash1(float2(f, 3.0)), k = hash1(float2(f, 9.0));
        if (i < 5) {
            // Towards us, on the road behind the tram stop, from there out to the left.
            float gone = fract(f * 0.2 + 0.17 * h + s.road.x * 0.0056), x = 1880.0 - 1960.0 * pow(gone, 1.2);
            float y = x > 1620.0 ? mix(2192.0, 2184.0, (x - 1620.0) / 250.0) : x > 1340.0 ? mix(2211.0, 2192.0, (x - 1340.0) / 280.0) : x > 760.0 ? mix(2224.0, 2211.0, (x - 760.0) / 580.0) : x > 380.0 ? mix(2262.0, 2224.0, (x - 380.0) / 380.0) : mix(2312.0, 2262.0, x / 380.0);
            float2 at = crossFull(x, y + 14.0 * (fract(k * 7.3) - 0.6)); float light = mix(0.45 + 1.0 * s.kick, 0.75, still) * mix(0.6, 1.25, h) * mix(1.0, 0.65, gone) * smoothstep(0.0, 0.02, gone);
            car[i] = uint2(pack_float_to_unorm2x16(float2(at.x * 0.5 + 0.25, at.y)), pack_float_to_unorm2x16(float2(mix(8.0, 15.0, gone) * mix(0.68, 1.35, k) / 4592.0 * 50.0, light * 0.25)));
        } else {
            // Away from us, out from behind the far stop and up the road until the haze has them.
            const float3 way[7] = { float3(935, 440, 142), float3(858, 404, 134), float3(806, 338, 112), float3(787, 288, 86), float3(777, 252, 60), float3(770, 228, 38), float3(766, 214, 20) };
            float gone = fract((f - 5.0) / 3.0 + 0.10 * h + s.road.y * 0.0030), on = gone * 6.0; int n = min(5, int(on)); float3 at = mix(way[n], way[n + 1], on - float(n)); float2 c = crossFull(2700.0 + at.x / 1.5, 1750.0 + at.y / 1.5);
            float light = mix(0.55 + 0.75 * s.snare, 0.70, still) * smoothstep(1.0, 0.80, gone);
            car[i] = uint2(pack_float_to_unorm2x16(float2(c.x * 0.5 + 0.25, c.y)), pack_float_to_unorm2x16(float2(at.z / 1.5 * mix(0.90, 1.08, k) / 4592.0 * 10.0, light * 0.25)));
        }
    }
    o.c0 = uint4(car[0], car[1]); o.c1 = uint4(car[2], car[3]); o.c2 = uint4(car[4], car[5]); o.c3 = uint4(car[6], car[7]);
    return o;
}
constant float3 crossWarm = float3(1.0, 0.80, 0.62), crossRed = float3(1.0, 0.035, 0.012), crossGreen = float3(0.015, 0.68, 0.56), crossAmber = float3(1.0, 0.36, 0.012);
/// The light that was there, from what the photograph kept of it: `finish` turns it back into the same.
/// (Its blacks were lifted when it was printed: they are black again, and rain has a dark sky to be seen against.)
static float3 crossSeen(float3 c) { const float3 floor_ = float3(0.034, 0.050, 0.061); return max(0.0, c - floor_) / (1.0 - floor_); }
static float3 crossLight(float3 c) { return -log(1.0 - min(pow(crossSeen(c), float3(2.2)), 0.972)) / 1.15; }
/// Light parted by its colour: what a red lamp gave, what a green one, and what white ones did.
struct CrossPart { float3 red, green; float white; };
static CrossPart crossApart(float3 c) { CrossPart p; float3 w = c / crossWarm; p.white = min(w.x, min(w.y, w.z)); float3 rest = max(0.0, c - p.white * crossWarm); float side = max(rest.y, rest.z), k = smoothstep(-0.25, 0.25, (rest.x - side) / (rest.x + side + 1e-4)); p.red = rest * k; p.green = rest * (1.0 - k);
    // (The blown middle of a lamp is white, whatever its colour: all of it is its lamp's.)
    float top = max(c.x, max(c.y, c.z)), pale = smoothstep(0.50, 0.72, min(c.x, min(c.y, c.z)) / (top + 1e-4)); p.red *= 1.0 - pale; p.green *= 1.0 - pale; p.white = mix(p.white, top, pale); return p; }
static float most(float3 c) { return max(c.x, max(c.y, c.z)); }
#define LAMP(id) crossOpen((id) & 1 ? t[(id) >> 1].zw : t[(id) >> 1].xy)
/// The signals: where (on the picture), how large its white middle is, and how far it shines about it (shares of the width).
constant float4 crossSigns[9] = { float4(0.0), float4(0.1570, 0.4860, 0.0060, 0.066), float4(0.2719, 0.4607, 0.0054, 0.052), float4(0.2833, 0.4964, 0.0082, 0.050), float4(0.4375, 0.1121, 0.0079, 0.078), float4(0.5636, 0.5188, 0.0031, 0.030), float4(0.5982, 0.5146, 0.0034, 0.026), float4(0.6033, 0.5299, 0.0045, 0.024), float4(0.7867, 0.4217, 0.0078, 0.074) };
static float crossFrom(int id, float2 uv) { return length((uv - crossSigns[id].xy) * float2(1.0, 0.5625)); }
/// A place's light put together again from the lamps it is of. `wet`: how much of it is the road, which
/// mirrors whichever lens is lit; elsewhere only a signal's own is here. `on`: how far it is in the light of its red signal and of its green one.
static float3 crossTogether(CrossPart p, float3 map, thread const uint4 *t, float wet, float2 on) {
    int both = int(map.x * 255.0 + 0.5), r = both >> 4, g = both & 15, w = int(map.y * 255.0 + 0.5) & 31; float4 a = LAMP(r), b = LAMP(g), d = LAMP(w), haze = LAMP(31); float3 c = 0.0;
    // (The road goes up and down further than the lamps: they are too bright to look at, and it is not.)
    a.xyz *= mix(1.0, a.x + a.y + a.z, 0.45 * wet); b.xyz *= g == 11 ? 1.0 : mix(1.0, b.x + b.y + b.z, 0.45 * wet); if (w < 9) d.xyz *= mix(1.0, d.x + d.y + d.z, 0.45 * wet);
    c += p.red * mix(0.9, a.x, on.x); c += wet * most(p.red) * (crossAmber * a.y + crossGreen * a.z);
    if (g == 11) c += most(p.green) * b.xyz; else { c += p.green * mix(0.9, b.x, on.y); c += wet * most(p.green) * 1.3 * (crossAmber * b.y + crossRed * b.z); }
    // (A signal that is out leaves the night air about it as it is round about, not a black disc.)
    if (wet < 0.5) { c += p.red * 0.9 * min(1.0, 0.016 / (most(p.red) + 1e-5)) * on.x * saturate(1.0 - a.x); if (g != 11) c += p.green * 0.9 * min(1.0, 0.022 / (most(p.green) + 1e-5)) * on.y * saturate(1.0 - b.x); }
    float3 white; if (w < 9) { bool ours = w == 3 || w == 4 || w > 6; white = float3(1.0, 0.95, 0.90) * mix(sqrt(d.x), d.x, wet) + wet * (mix(crossWarm, crossAmber, 0.25) * d.y + mix(crossWarm, ours ? crossRed : crossGreen, 0.18) * d.z); } else white = d.xyz * mix(1.0, d.w, wet);
    return c + p.white * mix(haze.xyz, white, map.z);
}
/// How far a place is in the light of the signals it is numbered with.
static float2 crossNear(int red, int green, float2 uv) { float2 on = 1.0; if (red < 9) on.x = smoothstep(crossSigns[red].w, 0.55 * crossSigns[red].w, crossFrom(red, uv)); if (green < 9) on.y = smoothstep(crossSigns[green].w, 0.55 * crossSigns[green].w, crossFrom(green, uv)); return on; }
/// How far apart a signal's outer lenses are (shares of the picture's height), and which way the other one is.
static float crossLens(int id) { const float far_[9] = { 0.0, 85.0, 90.0, -100.0, -118.0, 50.0, 46.0, -58.0, -122.0 }; return far_[id] / 2583.0; }

/// Rain, `k` how near: short and slow far off, long and faint close by. Each drop falls at its own speed.
static float crossRain(float2 p, float k, float t, float much) {
    float across = mix(74.0, 17.0, k), up = mix(15.0, 1.5, k), slant = 0.20 + 0.04 * sin(t * 0.21) + 0.05 * k; float2 q = float2((p.x + p.y * slant) * across, p.y * up);
    float col = floor(q.x), h = hash1(float2(col, 7.0 + k * 31.0)), fall = q.y + t * mix(7.6, 5.4, k) * (0.82 + 0.36 * h) + h * 37.0, cell = floor(fall); float2 r = hash2(float2(col + 13.0 * k, cell));
    float x = (fract(q.x) - 0.5 - 0.7 * (r.x - 0.5)) / mix(0.10, 0.065, k), y = fract(fall), length_ = mix(0.25, 0.55, r.y);
    return exp(-x * x) * smoothstep(0.0, 0.10, y) * smoothstep(length_, length_ * 0.6, y) * smoothstep(1.02 - much, 1.20 - much, r.x * 0.5 + 0.5 * h + 0.2 * r.y) * mix(0.4, 1.0, r.y);
}
fragment half4 wlWetCrossingBackground(CrossLit in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> photo [[texture(0)]], texture2d<float> lamps [[texture(1)]], texture2d<float> cars [[texture(2)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge), near(filter::nearest, address::clamp_to_edge);
    const uint4 t[16] = { in.a0, in.a1, in.a2, in.a3, in.a4, in.a5, in.a6, in.a7, in.a8, in.a9, in.b0, in.b1, in.b2, in.b3, in.b4, in.b5 };
    float2 p = at2(in.position, u); float wide = u.size.x / u.size.y, fit = max(wide / (16.0 / 9.0), 1.0), now = u.time; float2 uv = float2(p.x * (9.0 / 16.0), -p.y) / fit + 0.5;
    float3 seen = photo.sample(fine, uv).rgb, c; float road = smoothstep(0.652, 0.690, uv.y); float3 map = lamps.sample(near, uv).rgb; float grain = 1.0, run = 0.0;
    if (uv.y > 0.652) {
        // The water on the road: what it mirrors sways, further the nearer it is; ripples run down to you, as strong as the bass was when they set out.
        float deep = max(0.0, uv.y - 0.600), Y = 0.11 / deep, down = uv.y - 0.652; float2 on = float2((uv.x - 0.64) * Y * 3.0, Y);
        float bass = crisp(heard(s, down * 1.7, 0.05)) * (1.0 - s.state.y), swell = sin(Y * 34.0 + now * 5.2 + 1.4 * noise1(on * 2.3)) * bass;
        float2 stir = float2(noise1(float2(on.x * 2.2 + 3.0, Y * 30.0 + now * 1.3)) - 0.5, noise1(float2(on.x * 3.1 + 40.0, Y * 24.0 + now * 1.1)) - 0.5) + 0.5 * float2(noise1(float2(on.x * 7.0, Y * 80.0 + now * 2.6)) - 0.5, 0.0);
        float2 off = float2(stir.x * 0.050 + swell * 0.042, stir.y * 0.050 + swell * 0.030) * road * min(1.0, deep * 3.4);
        float3 here = pow(photo.sample(fine, uv, level(3.6)).rgb, float3(2.2)), there = pow(photo.sample(fine, uv + off, level(3.6)).rgb, float3(2.2));
        // The stones stay where they are: only the light on them moves.
        float3 light = crossLight(seen) * clamp(mix(float3((dot(there, float3(0.333)) + 0.006) / (dot(here, float3(0.333)) + 0.006)), (there + 0.006) / (here + 0.006), 0.62), 0.15, 2.8);
        grain = clamp(dot(seen, float3(0.333)) / max(0.03, pow(dot(here, float3(0.333)), 0.4545)), 0.0, 2.2);
        CrossPart part = crossApart(light); int both = int(map.x * 255.0 + 0.5); float2 lit_ = mix(crossNear(both >> 4, both & 15, uv), 1.0, smoothstep(0.0, 0.35, road)); float loose = (hash1(floor(uv * float2(900.0, 700.0))) - 0.5) * 0.007; c = 0.0;
        for (int k = 0; k < 5; k++) { float2 to = uv + off + float2((float(k) - 2.0) * 0.007 + loose, 0.0); to.y = max(to.y, uv.y > 0.668 ? 0.668 : uv.y); c += crossTogether(part, lamps.sample(near, to).rgb, t, smoothstep(0.0, 0.35, road), lit_) / 5.0; }
        // It glitters as the water runs over it, and a hat is drops landing here and there.
        run = noise1(float2(on.x * 5.0 + 9.0, Y * 60.0 - now * 1.7)) * noise1(float2(on.x * 2.0 - now * 0.25, Y * 14.0 + now * 0.7)); c *= mix(1.0, 0.46 + 2.75 * run, road);
        float own = hash1(floor(float2(on.x * 46.0, Y * 230.0))); c *= 1.0 + 6.0 * road * glint(s, own, 0.40) * smoothstep(0.90, 1.30, grain);
    } else {
        int both = int(map.x * 255.0 + 0.5), ids[2] = { both >> 4, both & 15 };
        CrossPart part = crossApart(crossLight(seen)); c = crossTogether(part, map, t, 0.0, crossNear(ids[0], ids[1], uv));
        // A signal that has changed shows another lens, above or below: its own is dark, and the light is that of the one over the
        // road, as the photograph has it (up to its left, where nothing is before it), in the lens's colour.
        for (int k = 0; k < 2; k++) { int id = ids[k]; if (id > 8) continue; float4 e = LAMP(id); if (e.w < 0.1 && e.x > 0.3) continue; float gone = 1.0 - min(1.0, e.x * 2.0);
            float from_ = crossFrom(id, uv) / crossSigns[id].z; float3 night = k == 1 ? float3(0.0016, 0.0190, 0.0165) : float3(0.0145, 0.0016, 0.0012);   // (the glass is dark, the air about it is not)
            c = mix(c, night * mix(0.30, 1.0, smoothstep(0.55, 1.25, from_)), gone * smoothstep(2.6, 1.5, from_)); }
        for (int k = 0; k < 2; k++) { int id = ids[k]; if (id > 8) continue; float4 e = LAMP(id), sign = crossSigns[id]; if (e.w < 0.1) continue; float d = crossLens(id) * e.w; float2 off = (uv - sign.xy - float2(d * 0.02, d)) * float2(1.0, 0.5625) * (crossSigns[4].z / sign.z); float far_ = length(off); if (far_ > 0.078) continue;
            float turn = 3.75 + 0.35 * sin(2.0 * atan2(off.y, off.x) + float(id)); CrossPart q = crossApart(crossLight(photo.sample(fine, crossSigns[4].xy + far_ * float2(cos(turn), sin(turn) / 0.5625), level(1.0)).rgb)); q.white = q.white * q.white / (q.white + 0.5); bool ours = k == 1; float3 lens = crossAmber * e.y + (ours ? crossRed : crossGreen * 1.15) * e.z;
            c += (most(q.green) * 1.35 * lens + 1.9 * q.white * sqrt(e.y + e.z) * mix(float3(1.0, 0.84, 0.66), lens / max(0.05, e.y + e.z), 0.12)) * smoothstep(0.078, 0.050, far_); }
        // Sheets of rain drift through the light.
        c *= mix(1.0, 0.72 + 0.56 * layers<2>(float2(uv.x * 7.0 + now * 0.22, uv.y * 4.0 - now * 0.30)) * 1.33, smoothstep(0.652, 0.60, uv.y));
    }
    // Cars: headlamps on their way out to the left, behind whatever stands there, and tail lamps going up the road.
    float before = (int(map.y * 255.0 + 0.5) & 32) != 0 ? 0.0 : 1.0; const uint4 traffic[4] = { in.c0, in.c1, in.c2, in.c3 };
    if (uv.y > 0.52) for (int i = 0; i < 8; i++) {
        uint2 e = i & 1 ? traffic[i >> 1].zw : traffic[i >> 1].xy; float2 at = unpack_unorm2x16_to_float(e.x), more = unpack_unorm2x16_to_float(e.y); at.x = at.x * 2.0 - 0.5; float light = more.y * 4.0, f = float(i), h = hash1(float2(f, 21.0)); float2 d = float2(uv.x - at.x, (uv.y - at.y) * 0.5625);
        if (i < 5) {
            float r = more.x / 50.0; if (abs(d.x) < r * 9.0 && abs(d.y) < r * 7.0 && uv.y < 0.70) {
                float2 q = d / r; float own = hash1(float2(f, 33.0)), one = length(q * float2(1.0, mix(0.85, 1.05, h))), two = length((q - float2(mix(2.0, 3.6, h), mix(-0.30, 0.05, own))) * float2(1.0, mix(1.1, 0.9, own))) * mix(1.0, 1.35, own), disc = exp(-pow(one, 2.6)) + mix(1.0, 0.45, own) * exp(-pow(two, 2.6)), air = 0.085 / (1.0 + 0.55 * one * one) + 0.06 / (1.0 + 0.55 * two * two);
                c += mix(float3(1.0, 0.74, 0.44), float3(0.72, 0.90, 1.0), smoothstep(0.2, 0.7, own)) * light * (disc * 9.0 + air * 2.2 * smoothstep(8.0, 2.0, one)) * before; }
            // Under it on the wet road.
            float x = d.x - 0.068 * d.y - r; if (road > 0.0 && abs(x) < 0.05) c += float3(0.95, 0.90, 0.78) * light * road * before * 0.50 * pow(grain, 3.0) * run * run * 4.0 * exp(-pow(x / (0.007 + 0.03 * (uv.y - 0.652)), 2.0)) * exp(-(uv.y - 0.652) * 7.0) * smoothstep(0.40, 0.34, at.x);
        } else {
            float r = more.x / 10.0 / 0.78; float2 q = d / float2(r, r * 0.8125) + 0.5; if (q.x > 0.0 && q.y > 0.0 && q.x < 1.0 && q.y < 1.0 && uv.y < 0.70) {
                float a = cars.sample(fine, float2(q.x * 0.5 + 0.5, q.y), level(0.0)).r * before; if (i == 6) q.x = 1.0 - q.x; float3 body = crossLight(cars.sample(fine, float2(q.x * 0.5, q.y), level(0.0)).rgb);
                // One is white, one dark, and one has no lamp up in its window.
                body *= mix(1.0, i == 5 ? 0.9 : i == 6 ? 0.10 : 0.34, smoothstep(0.40, 0.54, q.y)); if (i == 7) body = mix(body, float3(0.55, 0.13, 0.03), smoothstep(0.19, 0.10, length(q - float2(0.51, 0.25)))); c = mix(c, body * mix(float3(1.0, 0.55, 0.45), float3(0.8, 0.8, 0.85), h) * light, a * smoothstep(0.0, 0.25, light)); }
            float x = d.x - 0.068 * d.y; if (road > 0.0 && abs(x) < 0.05) c += crossRed * light * road * 0.16 * pow(grain, 3.0) * run * run * 4.0 * exp(-pow(x / (0.007 + 0.03 * (uv.y - 0.652)), 2.0)) * exp(-(uv.y - 0.652) * 5.0);
        }
    }
    // Rain, only where a lamp lights it, heavier with a snare.
    float3 air = crossSeen(photo.sample(fine, uv, level(6.0)).rgb); if (most(air) > 0.02) {
        air = crossTogether(crossApart(pow(air, float3(2.2))), float3(map.xy, max(map.z, 0.35)), t, 1.0, float2(1.0)); float much = 0.42 + 0.40 * s.snare, rain = 0.0;
        rain += 1.1 * crossRain(p, 0.0, now, much) + 1.0 * crossRain(p + 3.1, 0.4, now, much) + 0.45 * (1.0 - road) * crossRain(p + 7.7, 1.0, now, much * 0.9);
        c += min(air, 0.45) * rain * (1.5 + 2.2 * s.snare) * mix(1.0, 0.16, road);
    }
    return finish(c, in.position, u);
}
#undef LAMP

// MARK: - Pin Screen

// ------------------------------------------------------------------ pins
// The toy one presses a hand into: fifty-nine thousand steel pins in a dark plate, and the sound presses them out from behind.
struct Pin { float4 at, dark; };   // its height, how fast it slides, how high its neighbours stand, 1 once it has been placed; then for each lamp how high the shadow on it reaches, and how soft its edge is
constant int pinsWide = 256, pinsDeep = 230;
constant float pinStep = 0.0220, pinThick = 0.0092;
/// Where pin `n` stands on the plate, z towards the eye; the nearest row is the first.
static float2 pinPlace(int c, int r) { float2 j = hash2(float2(c, r) + 7.0) - 0.5; return (float2(float(c) - 127.5 + 0.5 * float(r & 1), (114.5 - float(r)) * 0.8660) + 0.13 * j) * pinStep; }
/// The two lamps: a large soft one beyond the plate, a small one low at the left.
static float3 pinLampA(float t) { return float3(1.35 + 0.45 * sin(t * 0.11), 1.42 + 0.10 * sin(t * 0.17), -1.80 + 0.25 * cos(t * 0.09)); }
static float3 pinLampB(float t) { return float3(-3.9, 1.62, 0.75 + 0.95 * sin(t * 0.13 + 1.0)); }
/// The small one is a spot: how much of it falls at `q`.
static float pinSpot(float2 q, float t) { float2 d = (q - float2(0.42 + 0.30 * sin(t * 0.12), 0.22 + 0.22 * cos(t * 0.15))) * float2(0.80, 1.0); return 0.035 + smoothstep(1.55, 0.25, length(d)); }
/// A ball pressed in from behind: `up` how far, `wide` its half width there.
static float pinBall(float2 d, float up, float wide) { if (up < 1e-3) return 0.0; float r = (wide * wide + up * up) / (2.0 * up), k = r * r - dot(d, d); return k <= 0.0 ? 0.0 : max(0.0, sqrt(k) - (r - up)); }
/// The music as a level, of which the gaps between the notes are part (measured against two songs: of the voice the loudest few of its bands say
/// most, their mean very little, and a band held against its own last second less than the band itself). 0...1, and less in a quiet passage.
static float pinLevel(S s, int from, int to, float hard, float low, float wide) { float v = 0.0, reach = 0.42 + 0.68 * s.info.z; for (int k = from; k < to; k++) v += pow(max(0.0, s.bands[k]), hard); v = pow(v / float(to - from), 1.0 / hard) / reach; return clamp((v - low) / wide, 0.0, 1.1) * mix(0.55, 1.0, smoothstep(0.05, 0.7, s.info.z)); }
static float pinBass(S s) { return pinLevel(s, 6, 19, 2.0, 0.40, 0.40); }
static float pinVoice(S s) { return pinLevel(s, 21, 45, 12.0, 0.54, 0.32); }
static float pinHats(S s) { return pinLevel(s, 56, 63, 6.0, 0.32, 0.45); }
/// One note's own: band `x` with its neighbours.
static float pinNote(S s, float x) { int k = int(clamp(x, 0.0, 1.0) * 60.0); return pinLevel(s, k, k + 4, 4.0, 0.36, 0.48); }
/// How far out the sound presses the plate at `q`.
static float pinPressed(float2 q, S s) {
    float t = s.info.w, h = 0.045 + 0.030 * sin(q.x * 1.3 + q.y * 0.8 + t * 0.35);
    // The spectrum, low notes at the left: nine soft hills that wander.
    for (int k = 0; k < 9; k++) {
        float f = float(k), x = (f + 0.5) / 9.0, v = pinNote(s, 0.03 + 0.86 * x); v = v * (0.35 + 0.65 * v);
        float2 c = float2(mix(-2.35, 2.35, x) + 0.16 * sin(t * 0.23 + f * 1.9), 0.95 * sin(f * 2.4 + 0.6 + t * 0.10) + 0.25 * sin(t * 0.19 + f * 3.1)), d = (q - c) * float2(1.0, 0.72); float w = 0.30 + 0.06 * sin(f * 4.0);
        h += 0.42 * v * exp(-dot(d, d) / (w * w));
    }
    // With nothing playing, three slow swells go about under it.
    float rests = max(0.42, s.state.y); for (int k = 0; k < 3; k++) { float f = float(k); float2 d = q - float2(0.25 + 1.35 * sin(t * (0.19 + 0.04 * f) + f * 2.3), 0.15 + 0.80 * cos(t * (0.23 - 0.03 * f) + f * 1.7)); h += rests * (0.44 - 0.07 * f) * exp(-dot(d, d) * (2.6 + 1.5 * f)); }
    // The bass: one broad deep swell.
    { float2 d = q - float2(-0.62 + 0.30 * sin(t * 0.13), 0.38 + 0.25 * cos(t * 0.17)); h += 0.54 * pinBass(s) * exp(-dot(d, d) * 0.95); }
    // The voice: a long ridge as high as its note, that has come along it.
    { float along = (q.x + 2.3) / 4.6, z = -0.55 + 0.35 * sin(q.x * 1.1 + t * 0.21) + 0.12 * sin(q.x * 2.7 - t * 0.17), ago = max(0.0, abs(along - 0.62)) * 2.6; float2 a = 0.5 * (tune(s, ago) + tune(s, ago + 0.08)); float d = (q.y - z) / 0.24; h += a.y * (0.10 + 0.44 * a.x) * exp(-d * d) * smoothstep(-0.05, 0.25, along) * smoothstep(1.05, 0.75, along); }
    // A kick: a ball comes up near the middle, and sinks.
    for (int k = 0; k < 3; k++) { float4 e = s.hits[k]; if (e.x > 0.9 || e.y <= 0.0) continue; float2 c = float2(0.62 + 0.55 * (fract(e.w * 17.3) - 0.5), 0.42 + 0.40 * (fract(e.w * 7.9) - 0.5)); float up = 0.66 * e.y * smoothstep(0.0, 0.09, e.x) * (1.0 - smoothstep(0.10, 0.62, e.x)); h = max(h, h * 0.45 + pinBall(q - c, up, 0.50)); }
    return h;
}
kernel void wlPinsStep(device Pin *all [[buffer(0)]], constant Plate &plate [[buffer(1)]], S s [[buffer(3)]], uint n [[thread_position_in_grid]]) {
    if (n >= uint(pinsWide * pinsDeep)) return; int c = int(n) % pinsWide, r = int(n) / pinsWide; Pin p = all[n]; float2 q = pinPlace(c, r); float own = hash1(float2(c, r) * 1.31 + 3.0);
    float to = pinPressed(q, s) + 0.010 * (own - 0.5);
    // A snare rattles a patch of them, each by its own amount.
    for (int k = 8; k < 11; k++) { float4 e = s.hits[k]; if (e.x > 0.6 || e.y <= 0.0) continue; float2 d = q - float2(0.9 + 1.6 * (fract(e.w * 13.7) - 0.5), -0.2 + 1.5 * (fract(e.w * 5.3) - 0.5)); float much = exp(-dot(d, d) * 7.0), leap = fract(own * 37.0 + e.w * 11.0); to += 0.34 * e.y * much * leap * leap * smoothstep(0.0, 0.05, e.x) * exp(-e.x * 8.0); }
    to += 0.050 * glint(s, own, 0.035);
    float quick = 24.0 + 12.0 * own; if (p.at.w < 0.5) { p.at = float4(to, 0.0, to, 1.0); }
    p.at.y += (quick * quick * (to - p.at.x) - 1.75 * quick * p.at.y) * plate.step; p.at.x = max(0.004, p.at.x + p.at.y * plate.step);
    // What stands round it, and what stands between it and each lamp.
    float round = 0.0; for (int j = 0; j < 6; j++) { int a = j < 2 ? 0 : j < 4 ? 1 : -1, b = j == 0 ? -1 : j == 1 ? 1 : (j & 1) - 1 + (r & 1); round += all[clamp(r + a, 0, pinsDeep - 1) * pinsWide + clamp(c + b, 0, pinsWide - 1)].at.x / 6.0; }
    p.at.z = round;
    float t = s.info.w; float4 dark = 0.0;
    for (int l = 0; l < 2; l++) {
        float3 lamp = l == 0 ? pinLampA(t) : pinLampB(t); float2 way = lamp.xz - q; float far = length(way), rise = (lamp.y - p.at.x) / far, big = l == 0 ? 0.55 : 0.10; way /= far; float best = 1e3, line = -1.0, soft = 0.01;
        for (int k = 0; k < 11; k++) { float d = pinStep * (1.1 + 0.95 * float(k) + 0.62 * float(k * k)); if (d > far) break; float2 g = (q + way * d) / pinStep; int rr = int(rint(114.5 - g.y / 0.8660)); if (rr < 0 || rr >= pinsDeep) break; int cc = int(rint(g.x + 127.5 - 0.5 * float(rr & 1))); if (cc < 0 || cc >= pinsWide) break;
            float above = all[rr * pinsWide + cc].at.x - d * rise, w = 0.004 + big * d / far * 0.8, m = (p.at.x - above) / w; if (m < best) { best = m; line = above; soft = w; } }
        if (l == 0) dark.xy = float2(line, soft); else dark.zw = float2(line, soft);
    }
    p.dark = dark; all[n] = p;
}
static Cam pinCam(U u, S s) {
    float shape = u.size.x / u.size.y, wide = max(1.0, shape / 1.80); float t = u.flow; float3 at = float3(0.22, 0.10, 0.02 - 0.50 * (wide - 1.0));
    float turn = -0.42 + 0.030 * sin(t * 0.10), up = 0.62 + 0.018 * sin(t * 0.13 + 1.0); return look(at + 6.2 * float3(sin(turn) * cos(up), sin(up), cos(turn) * cos(up)), at, 5.5 * wide, u);
}
struct PinLight { float3 a, b, fill, side; };
/// Less of a colour in it, or with `much` below 0 more.
static float3 pinPaler(float3 c, float much) { return max(0.0, mix(c, float3(dot(c, float3(0.3, 0.5, 0.2))), much)); }
/// (The large lamp has two of the colours in it, one at each end.)
/// The narrow lamp is the voice: how bright it is now.
static float pinLamp(S s) { return 0.34 + 1.10 * pinVoice(s); }
static PinLight pinLight(Stops stops, float2 q) { PinLight l; l.a = pinPaler(mix(album(stops, 3.0, 0.72), album(stops, 1.0, 0.78), smoothstep(-1.5, 0.9, q.x + 0.4 * q.y)), -0.22); l.b = pinPaler(album(stops, 0.0, 0.68), -0.22); l.fill = album(stops, 2.0, 0.50); l.side = album(stops, 4.0, 0.62); return l; }
/// What a lamp of half width `big` at `lamp` gives a piece of brushed steel: its glint, and a little spread by the pins round it.
static float2 pinShine(float3 p, float3 n, float3 v, float3 lamp, float big, float rough) {
    float3 l = lamp - p; float d2 = dot(l, l), d = sqrt(d2); l /= d; float nl = max(0.0, dot(n, l)), nv = max(0.05, dot(n, v)); float3 h = normalize(l + v); float nh = max(0.0, dot(n, h)), a = rough * rough, w = min(1.0, a + big / (2.4 * d)), k = w * w, den = nh * nh * (k - 1.0) + 1.0;
    float spec = k / (3.1416 * den * den) * (a / w) * (a / w) * 0.25 / max(0.12, mix(nl, nv, 0.5)); return float2(spec * nl, nl) / d2;
}
struct PinOut { float4 position [[position]]; float2 q; float3 foot [[flat]], v [[flat]]; float4 dark [[flat]]; float round [[flat]], own [[flat]]; half3 a [[flat]], b [[flat]], fill [[flat]], side [[flat]]; };
vertex PinOut wlPinsVertex(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], const device Pin *all [[buffer(4)]]) {
    int c = int(n) % pinsWide, r = int(n) / pinsWide; Pin p = all[n]; float2 q = pinPlace(c, r); Cam cam = pinCam(u, s); PinOut o; o.own = hash1(float2(c, r) * 1.31 + 3.0);
    o.foot = float3(q.x, p.at.x - pinThick, q.y); float3 to = normalize(cam.eye - o.foot), side = normalize(cross(float3(0, 1, 0), to)), up = cross(to, side);
    const float2 ring[5] = { float2(-1, 0), float2(1, 0), float2(-0.74, 0.74), float2(0.74, 0.74), float2(0, 1.03) }; float low = -min(o.foot.y + pinThick, 0.42) / pinThick * up.y;
    o.q = v < 2 ? float2(v == 0 ? -1.0 : 1.0, low) : ring[v - 2]; float3 at = o.foot + (side * o.q.x * 1.04 + (v < 2 ? float3(0, low / up.y, 0) : up * o.q.y)) * pinThick; o.q.x *= 1.04;
    o.position = seen(cam, at); o.dark = p.dark; o.round = p.at.z; o.v = to;
    // (One in twelve has a brighter tip, and the high notes show in those.)
    PinLight l = pinLight(stops, q); float tip = step(0.917, fract(o.own * 61.0)); l.a *= 1.0 + tip * 2.4 * pinHats(s); l.b *= 1.0 + tip * 1.6 * pinHats(s); o.a = half3(l.a); o.b = half3(l.b * pinSpot(q, s.info.w) * pinLamp(s)); o.fill = half3(l.fill); o.side = half3(l.side); return o;
}
fragment half4 wlPinsFragment(PinOut in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    float3 v = in.v, side = normalize(cross(float3(0, 1, 0), v)), up = cross(v, side), front = cross(side, float3(0, 1, 0));
    float a = clamp(in.q.x, -0.98, 0.98), b = in.q.y, deep = sqrt(1.0 - a * a); float3 n; float y;
    if (b > -v.y * deep) { n = side * a + up * b + v * sqrt(max(0.0, 1.0 - a * a - b * b)); n = normalize(n); y = in.foot.y + n.y * pinThick; float out = length(n.xz); n = normalize(float3(n.xz * out * out, n.y)); }
    else { n = side * a + front * deep; y = in.foot.y + (b + v.y * deep) / up.y * pinThick; }
    float3 lean = float3(fract(in.own * 91.0) - 0.5, 0.0, fract(in.own * 57.0) - 0.5) * 0.16; n = normalize(n + lean);
    float3 p = float3(in.foot.x, y, in.foot.z) + n * pinThick; float t = s.info.w, rough = 0.36 + 0.14 * fract(in.own * 23.0);
    float2 lit_ = smoothstep(-1.0, 1.0, (y - in.dark.xz) / in.dark.yw); float open = exp(-max(0.0, in.round - y) / (2.2 * pinStep));
    float2 A = pinShine(p, n, v, pinLampA(t), 0.55, rough) * lit_.x, B = pinShine(p, n, v, pinLampB(t), 0.10, rough) * lit_.y;
    float steel = 0.80 + 0.35 * fract(in.own * 7.0);
    // The dim room they mirror: a wall at the right in one colour, the ceiling in another.
    float3 r = reflect(-v, n), room = float3(in.side) * 0.115 * smoothstep(0.05, 0.95, dot(r, float3(0.80, 0.10, 0.59))) + float3(in.fill) * 0.030 * (0.25 + 0.75 * max(0.0, r.y));
    float3 c = float3(in.a) * (A.x * 170.0 + A.y * 0.60) + float3(in.b) * (B.x * 860.0 + B.y * 4.3) + room * open * 0.45; c *= steel;
    return finish(c, in.position, u);
}
struct PinFrame { float4 position [[position]]; float3 p, n; };
vertex PinFrame wlPinsFrame(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]]) {
    // Four bars with a slanted edge: `turn` round the plate. Its section, from outside to inside.
    const float2 section[10] = { float2(0.30, -0.5), float2(0.30, 0.102), float2(0.30, 0.102), float2(0.290, 0.112), float2(0.290, 0.112), float2(0.034, 0.112), float2(0.034, 0.112), float2(0.020, 0.098), float2(0.020, 0.098), float2(0.020, -0.05) }; uint f = min(v / 6, 4u), k = v % 6; bool end = k == 1 || k == 2 || k == 4, over = k == 2 || k == 4 || k == 5;
    float2 half_ = float2(128.0, 115.0 * 0.866) * pinStep, a = section[f * 2], b = section[f * 2 + 1], w = over ? b : a; bool across = n < 2; float way = n % 2 ? 1.0 : -1.0; float along = (end ? 1.0 : -1.0);
    float3 p, m; float2 d = normalize(float2(b.y - a.y, a.x - b.x)); if (across) { p = float3(along * (half_.x + w.x), w.y, way * (half_.y + w.x)); m = float3(0, d.y, way * d.x); } else { p = float3(way * (half_.x + w.x), w.y, along * (half_.y + w.x)); m = float3(way * d.x, d.y, 0); }
    PinFrame o; if (v >= 30) p = float3(0, -9, 0); o.p = p; o.n = m; o.position = seen(pinCam(u, s), p); return o;
}
fragment half4 wlPinsFrameFragment(PinFrame in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    Cam cam = pinCam(u, s); float3 v = normalize(cam.eye - in.p), n = normalize(in.n); PinLight l = pinLight(stops, in.p.xz); float t = s.info.w; float grain = noise1(in.p.xz * 320.0) - 0.5; n = normalize(n + 0.03 * float3(grain, 0, noise1(in.p.zx * 290.0) - 0.5));
    float2 A = pinShine(in.p, n, v, pinLampA(t), 0.55, 0.55), B = pinShine(in.p, n, v, pinLampB(t), 0.10, 0.50); return finish(l.a * (A.x * 2.2 + A.y * 0.03) + l.b * (B.x * 14.0 + B.y * 0.16) * pinSpot(in.p.xz, t) * pinLamp(s) + l.fill * 0.004, in.position, u);
}
SCENE(wlPins) { float2 p = at2(in.position, u); return finish(album(stops, 2.0, 0.24) * (0.010 + 0.05 * exp(-dot(p - float2(-0.5, 0.6), p - float2(-0.5, 0.6)) * 2.0)), in.position, u); }

// MARK: - Northern Lights (27 Dec 2026)

// ================================================== Northern Lights, second version
// What changed from the first: the curtains have the cover's own full colours (green is one of four, not every other one); the
// photograph's grey haze under them is gone, and the air there has the light of what hangs over it; their foot fades out softly
// above the trees and no longer lies in closed loops; and one light (`north2Fall`) is worked out for each stretch of sky and
// falls from there on the grass, the tree tops and the outside of the tents, in the same frame.

/// The photograph's own green and what an album without colours gets.
constant float3 north2Green = float3(0.10, 0.93, 0.42), north2Teal = float3(0.05, 0.80, 0.86), north2Violet = float3(0.52, 0.30, 0.98), north2Rose = float3(0.95, 0.22, 0.56);
/// One of the cover's colours as a lit gas has it: clear, and no channel left over that would make it milky.
static float3 north2Clear(float3 c, float3 own) {
    c = northEye(c); float top = max3(c.r, c.g, c.b), low = min3(c.r, c.g, c.b); float3 clear = (c - 0.80 * low) / max(0.05, top - 0.80 * low);
    clear = mix(own, clear, smoothstep(0.05, 0.20, (top - low) / max(top, 0.05)));
    // Yellow light in the sky looks like a street's: it leans to amber or to green.
    return clear * mix(1.0, 0.88, smoothstep(0.55, 0.85, min(clear.r, clear.g)));
}
/// The light at `l` along a curtain, low down and high up: three of the cover's colours and the sky's green, one after another.
static float3 north2Ink(Stops stops, float l, float t, bool high) {
    float z = fract(0.085 * l + 0.010 * t + 0.10 * noise1(float2(l * 0.6, t * 0.05)) + 0.06) * 4.0, k = floor(z), f = smoothstep(0.30, 0.80, z - k);
    float3 a = north2Clear(album(stops, high ? 1.0 : 0.0, 0.70), high ? north2Violet : north2Teal), b = high ? north2Clear(album(stops, 3.4, 0.62), north2Rose) : north2Green,
           c = north2Clear(album(stops, high ? 4.0 : 2.0, 0.68), high ? north2Rose : north2Violet), d = north2Clear(album(stops, high ? 2.0 : 4.0, 0.70), high ? north2Violet : north2Teal);
    float3 from = k == 0.0 ? a : k == 1.0 ? b : k == 2.0 ? c : d, to = k == 0.0 ? b : k == 1.0 ? c : k == 2.0 ? d : a, m = mix(from, to, f);
    // Halfway between two far colours lies grey: it keeps its strength.
    float low = min3(m.r, m.g, m.b); return (m - 0.60 * low) * max(max3(from.r, from.g, from.b), max3(to.r, to.g, to.b)) / max(0.05, max3(m.r, m.g, m.b) - 0.60 * low);
}
/// With nothing playing, light runs along them by itself, in slow waves.
static float north2Wave(S s, float l, float t) { float w = noise1(float2(l * 0.50 - t * 0.66, t * 0.21)), v = noise1(float2(l * 0.38 + t * 0.44, 5.0 - t * 0.17)); return mix(1.0, 0.26 + 2.7 * smoothstep(0.25, 0.75, w) * (0.32 + v), s.state.y); }
/// Patches of a curtain that come and go.
static float north2Patch(float l, float f, float t) { return smoothstep(0.22, 0.72, noise1(float2(l * 0.85 - t * 0.10 + f * 5.0, t * 0.11 + f))); }
/// A snare: rays leap up over a stretch of it, another each time.
static float north2Leap(S s, float l, float f) { float sum = 0.0; for (int e = 8; e < 12; e++) { float4 hit = s.hits[e]; if (hit.x > 1.6 || hit.y <= 0.0) continue; float c = mix(-2.6, 3.4, fract(hit.w * 7.31 + f * 0.37)), w = (l - c) / 1.15; sum += hit.y * exp(-w * w) * smoothstep(0.0, 0.11, hit.x) * exp(-hit.x * 2.7); } return sum; }
/// A kick: a brightening that runs out both ways along the foot.
static float north2Kick(S s, float l, float f) { float sum = 0.0; for (int e = 0; e < 4; e++) { float4 hit = s.hits[e]; if (hit.x > 1.6 || hit.y <= 0.0) continue; float c = mix(-1.8, 2.4, fract(hit.w * 5.17 + f * 0.29)), away = abs(l - c) - 4.6 * hit.x; sum += hit.y * exp(-hit.x * 2.6) * (away > 0.0 ? exp(-away * away * 3.0) : exp(-away * away * 0.8)); } return sum * (1.0 - 0.6 * s.state.y); }
/// What comes down from the sky on the land under it, at `x` across (0...1): the nearest curtain's light there, as it is this moment.
static float3 north2Fall(Stops stops, U u, S s, float x) {
    float l = (x - 0.5) * northWide * 5.0, t = u.flow; float3 sum = 0.0;
    for (int k = -1; k <= 1; k++) { float at = l + 0.75 * float(k), loud = northLoud(s, 0.04 + 0.90 * clamp(x + 0.10 * float(k), 0.0, 1.0));
        float3 ink = north2Ink(stops, at, u.time, false); sum += (k == 0 ? 0.5 : 0.25) * northLinear(mix(ink, float3(dot(ink, float3(0.30, 0.55, 0.15))), 0.20)) * (north2Wave(s, at, u.time) * (0.38 + 0.72 * north2Patch(at, 0.0, t)) * (0.22 + 1.05 * loud + 0.7 * north2Leap(s, at, 0.0)) + 1.5 * north2Kick(s, at, 0.0)); }
    return sum;
}

// ------------------------------------------------ the sky
fragment half4 wlNorthernLights2Background(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> sky [[texture(0)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 uv = northAt(at2(in.position, u), u.size.x / u.size.y); if (uv.y > 0.85) return half4(0.0h, 0.0h, 0.0h, 1.0h);
    float t = u.flow, low = smoothstep(0.20, 0.55, uv.y);
    float2 way = float2(0.034 * (noise1(float2(uv.x * 3.1 - t * 0.050, t * 0.06)) - 0.5) + 0.012 * (noise1(float2(uv.x * 11.0 + t * 0.11, t * 0.13 + 7.0)) - 0.5), 0.026 * (noise1(float2(uv.x * 3.7 + t * 0.045, t * 0.08 + 3.0)) - 0.5)) * low;
    float3 c = sky.sample(fine, float2(uv.x + way.x, (uv.y + way.y) / northSkyTo)).rgb;
    float green = max(0.0, c.g - 0.5 * (c.r + c.b) - 0.045) * 1.35; green /= 1.0 + 0.9 * green; c = max(0.0, c - green * float3(0.72, 1.15, 0.15));
    // Without the haze: what is left of its light is the night's blue, and dark.
    float haze = dot(c, float3(0.30, 0.45, 0.25)); c = mix(c, haze * float3(0.55, 0.85, 1.35), 0.75 * low) * mix(1.0, 0.34, smoothstep(0.10, 0.34, haze));
    float x = clamp(uv.x, 0.0, 1.0), run = 0.55 + 0.75 * noise1(float2(uv.x * 7.0 - t * 0.22, uv.y * 2.0 + t * 0.10));
    float l = (uv.x - 0.5) * northWide * 5.0; float3 ink = north2Ink(stops, l, u.time, false);
    // The air under the curtains has a little of their light, most low down.
    float loud = northLoud(s, 0.04 + 0.90 * x), power = north2Wave(s, l, u.time) * (0.38 + 0.72 * north2Patch(l, 0.0, t)) * (0.24 + 0.9 * loud) + 0.7 * north2Kick(s, l, 0.0);
    c += ink * (0.55 * green * run * (0.35 + power) + 0.105 * power * smoothstep(0.30, 0.66, uv.y) * (0.55 + 0.45 * run));
    return northShown(c * (0.92 + 0.10 * s.pad), in.position, u);
}

// ------------------------------------------------ the curtains
struct North2Ray { float4 position [[position]]; float high [[centroid_perspective]], tall [[centroid_perspective]], kick [[centroid_perspective]], reach [[centroid_perspective]], edge [[flat]]; float3 ink [[centroid_perspective]], top [[centroid_perspective]]; };
static float2 north2Path(int k, float l, float t, float bass) {
    float2 p; float big, small, over, far;
    if (k == 0) { p = float2(l, 2.20 + 1.9 * smoothstep(-3.6, 0.6, l)); big = 0.46; small = 0.17; over = 0.26; far = 0.36; }
    else if (k == 1) { p = float2(l, 3.9 - 0.36 * l + 0.03 * l * l); big = 0.38; small = 0.15; over = 0.26; far = 0.40; }
    else { p = float2(l * 1.9, 7.6 + 4.2 * noise1(float2(l * 0.42 + 3.0, t * 0.03))); big = 0.44; small = 0.24; over = 0.35; far = 0.12; }
    float f = float(k) * 7.3, loose = (0.62 + 0.75 * bass), here = noise1(float2(l * 0.45 - t * 0.065 + f, t * 0.055)), some = noise1(float2(l * 0.80 + t * 0.050 + f, 9.0 - t * 0.07));
    float a = l * 1.9 - t * 0.190 + 2.2 * noise1(float2(l * 0.30 + f, t * 0.06)), b = l * 5.6 + t * 0.38 + 2.5 * noise1(float2(l * 0.9 - f, t * 0.11));
    float deep = big * loose * (0.35 + 1.15 * smoothstep(0.25, 0.75, here)), shallow = small * (0.7 + 0.5 * bass) * smoothstep(0.35, 0.80, some);
    // (A fold leans over; it does not close into a ring.)
    return p + float2(-over * sin(2.0 * a), 1.25 * sin(a)) * deep + float2(-far * sin(2.0 * b), 1.0 * sin(b)) * shallow;
}
vertex North2Ray wlNorth2Curtain(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    int k = n < 5 ? 0 : n < 8 ? 1 : 2, sheet = k == 0 ? int(n) : k == 1 ? int(n) - 5 : int(n) - 8; float sheets = k == 0 ? 5.0 : k == 1 ? 3.0 : 2.0, f = float(k);
    float q = float(v / 2) / float(northColumns - 1), l = k == 0 ? mix(-6.2, 6.8, q) : k == 1 ? mix(-1.6, 6.0, q) : mix(-6.4, 6.4, q), t = u.flow, thick = (float(sheet) + 0.5) / sheets - 0.5; thick += 0.45 / sheets * sin(float(sheet) * 2.4 + f);
    float own = t + 0.5 * thick; float2 p = north2Path(k, l, own, s.bass), d = north2Path(k, l + 0.012, own, s.bass) - north2Path(k, l - 0.012, own, s.bass); float along = max(length(d), 1e-4); d /= along;
    p += normalize(float2(p.y, -p.x)) * thick * (0.10 + (k == 2 ? 0.05 : 0.026) * p.y);
    North2Ray o; o.edge = k == 0 ? 0.17 : k == 1 ? 0.26 : 0.75;
    float side_ = abs(dot(float2(-d.y, d.x), normalize(p))), stack = smoothstep(0.0, 0.92, side_) * 1.15 / sqrt(side_ * side_ + 0.30);
    float3 foot = float3(p.x, 1.0, p.y); float x = clamp(0.5 + northLens * foot.x / (northUp + foot.z * northLevel) / northWide, -0.1, 1.1), loud = northLoud(s, 0.04 + 0.90 * (k == 1 ? 1.0 - x : x));
    float patch = north2Patch(l, f, t), bundle = noise1(float2(l * 4.6 - t * 0.42 + f * 3.0 + thick * 0.7, t * 0.35)), fine = noise1(float2(l * 13.0 + t * 0.8 + thick * 4.0, t * 0.9 + f)), hair = noise1(float2(l * 25.0 - t * 1.1 + thick * 37.0, t * 1.4 + thick * 9.0));
    float ray = (0.35 + 1.45 * bundle * bundle) * (0.50 + 0.80 * fine) * (0.76 + 0.48 * hair); if (k == 2) ray = 0.55 + 0.7 * bundle;
    float leap_ = north2Leap(s, l, f), kick = north2Kick(s, l, f);
    float ends = smoothstep(0.0, 0.10, q) * smoothstep(1.0, 0.90, q), strong = k == 0 ? 1.30 : k == 1 ? 0.42 : 0.26;
    float power = north2Wave(s, l + 0.7 * f, u.time) * strong * ends * stack * (0.30 + 0.80 * patch) * ray * (0.22 + 1.15 * loud + 0.9 * leap_ * (0.4 + fine)); power = 0.90 * (1.0 - exp(-power / 0.90));
    o.tall = 0.17 + 0.20 * bundle + 0.42 * loud * (0.25 + 1.0 * bundle) + 0.70 * leap_ * (0.20 + 1.1 * fine) + 0.06 * s.pad;
    o.kick = strong * ends * stack * kick * (0.45 + 0.8 * fine) * (0.4 + 0.6 * patch) / sheets * 3.4;
    o.reach = min(4.2, 0.9 + 3.6 * o.tall); float h = (v & 1) ? o.reach : 0.0; float3 at = float3(p.x, 1.0 + h, p.y); float z = at.y * northUp + at.z * northLevel; o.high = h;
    o.position = float4(northOn(northLens * float2(at.x, at.y * northLevel - at.z * northUp) / z, u), 0.5, 1.0) * z;
    o.ink = north2Ink(stops, l + 3.0 * f, u.time, false) * power / sheets; o.top = north2Ink(stops, l + 3.0 * f, u.time, true) * power / sheets * 0.85; return o;
}
fragment half4 wlNorth2CurtainFragment(North2Ray in [[stage_in]], U u [[buffer(0)]]) {
    float h = in.high, foot = smoothstep(0.0, in.edge, h); foot *= foot; float body = foot * (exp(-h / in.tall) + 0.20 * exp(-h / (in.tall * 1.9 + 0.25))) * (1.0 - smoothstep(0.45, 1.0, h / in.reach)) * 1.35;
    // Two colours one over the other, never the grey between them: the lower goes out as the upper comes.
    float up = smoothstep(0.25, 1.05, h); float3 c = (in.ink * (1.0 - up) + in.top * up * (0.8 + 0.5 * up)) * body + in.ink / max(1e-3, max3(in.ink.r, in.ink.g, in.ink.b)) * in.kick * foot * exp(-h * 4.0);
    c = mix(c, float3(dot(c, float3(0.30, 0.55, 0.15))), 0.13);
    return half4(half3(max(0.0, c + (hash1(in.position.xy + h) - 0.5) / 255.0)), 0.0h);
}

// ------------------------------------------------ what stands before it all
struct North2Land { float4 position [[position]]; float lampA [[flat]], lampB [[flat]], gust [[flat]]; float3 fall0 [[flat]], fall1 [[flat]], fall2 [[flat]], fall3 [[flat]], fall4 [[flat]]; };
vertex North2Land wlNorth2Land(uint v [[vertex_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    const float2 at[6] = { float2(-1, 0), float2(1, 0), float2(-1, 1), float2(1, 0), float2(1, 1), float2(-1, 1) }; North2Land o; float top = northOn(float2(0.0, 0.5 - 0.50), u).y; o.position = float4(at[v].x, mix(-1.0, top, at[v].y), 0.5, 1.0);
    o.lampA = northLamp(s, 0.03, 0.0, u.time, 1.0); o.lampB = northLamp(s, 0.17, 1.0, u.time, 2.3); o.gust = 0.7 + 0.5 * noise1(float2(u.time * 0.23, 1.0)) + 0.35 * s.bass;
    o.fall0 = north2Fall(stops, u, s, 0.08); o.fall1 = north2Fall(stops, u, s, 0.29); o.fall2 = north2Fall(stops, u, s, 0.50); o.fall3 = north2Fall(stops, u, s, 0.71); o.fall4 = north2Fall(stops, u, s, 0.92); return o;
}
fragment half4 wlNorth2LandFragment(North2Land in [[stage_in]], U u [[buffer(0)]], S s [[buffer(3)]], texture2d<float> ground [[texture(1)]], texture2d<float> shape [[texture(2)]], texture2d<float> lights [[texture(3)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 uv = northAt(at2(in.position, u), u.size.x / u.size.y), on = float2(uv.x, (uv.y - northFrom) / northRest); float3 part = lights.sample(fine, on).rgb; float t = u.time;
    float gust = in.gust * (0.35 + 1.2 * noise1(float2(uv.x * 4.0 - t * 0.35, uv.y * 2.0))), grass = smoothstep(0.80, 0.86, uv.y);
    float2 give = float2(0.0011 * sin(t * 1.15 + uv.x * 37.0) + 0.0021 * (noise1(float2(uv.x * 70.0 + t * 0.8, uv.y * 55.0)) - 0.5) + 0.0010 * (noise1(float2(uv.x * 190.0, uv.y * 130.0 - t * 1.9)) - 0.5), 0.0014 * (noise1(float2(uv.x * 80.0, uv.y * 80.0 + t * 1.3)) - 0.5) * (1.0 - 0.6 * grass)) * gust * part.b * (1.0 + 0.5 * grass);
    float2 there = on + float2(give.x, give.y / northRest); float a = shape.sample(fine, there).r; if (a < 0.004) discard_fragment();
    float3 shown = ground.sample(fine, there).rgb, c = northLinear(shown); float2 at = uv * float2(1500.0, 999.0);
    float2 one = northTent(at, float4(418.0, 429.0, 735.0, 0.0), float4(350.0, 511.0, 881.0, 0.0)), two = northTent(at, float4(614.0, 641.0, 766.0, 0.0), float4(535.0, 712.0, 910.0, 0.0));
    float2 da = (at - float2(438.0, 846.0)) / float2(62.0, 74.0), db = (at - float2(622.0, 868.0)) / float2(72.0, 78.0); float hotA = exp(-dot(da, da)), hotB = exp(-dot(db, db));
    float clothA = in.lampA * mix(0.30, 1.22, hotA), clothB = in.lampB * mix(0.40, 1.36, hotB);
    float3 warmA = mix(float3(1.0, 0.38, 0.05), float3(1.0, 0.83, 0.52), smoothstep(-0.1, 1.15, clothA)), warmB = mix(float3(1.0, 0.44, 0.14), float3(1.0, 0.86, 0.80), smoothstep(-0.1, 0.95, clothB));
    float3 lamp = (1.0 - 0.80 * part.r - 0.75 * part.g) + part.r * 1.75 * in.lampA + part.g * 1.65 * in.lampB; c *= mix(mix(lamp, clothA * warmA, one.x), clothB * warmB, two.x);
    // What falls on it all from the sky, stretch by stretch.
    float z = clamp((uv.x - 0.08) / 0.21, 0.0, 3.999), g = fract(z); int k = int(z); float3 sky = k == 0 ? mix(in.fall0, in.fall1, g) : k == 1 ? mix(in.fall1, in.fall2, g) : k == 2 ? mix(in.fall2, in.fall3, g) : mix(in.fall3, in.fall4, g);
    float lum = dot(shown, float3(0.30, 0.59, 0.11)), in_ = max(one.x, two.x), open = 1.0 - shape.sample(fine, there - float2(0.0, 0.070), level(5.0)).r;
    // The grass lies under all of it; of the trees the tops, where nothing stands between them and the sky; the tents' cloth from outside.
    // (At the leaves' edges the photograph has some of its own sky: they are no lighter there than the leaves further in. And what no lamp reaches is dark but for the sky.)
    float inner = dot(ground.sample(fine, there + float2(0.0, 0.014), level(3.0)).rgb, float3(0.30, 0.59, 0.11)), tree = (1.0 - grass) * (1.0 - in_), least = min(1.0, inner / max(lum, 0.01)); least = mix(1.0, least, tree * smoothstep(1.0, 0.80, shape.sample(fine, there, level(2.0)).r));
    lum *= least; c *= least * least * mix(1.0, mix(0.45, 1.0, smoothstep(0.02, 0.22, part.r + part.g)), tree);
    float leaf = 0.30 * lum + 1.1 * lum * lum, takes = mix(leaf * (0.10 + 0.62 * open) * a * a, 0.42 * leaf * (1.0 + 0.6 * smoothstep(0.86, 0.98, uv.y)), grass);
    takes = mix(takes, 0.040 * (0.4 + 0.6 * lum), in_); c += sky * takes * (1.0 - 0.45 * min(1.0, part.r + part.g));
    c = c / (1.0 + 0.12 * c); half4 o = northShown(northEye(c), in.position, u); return half4(o.rgb * half(a), half(a));
}

// MARK: - Blocks (27 Dec 2026)

// ================================================== Blocks, second version
// The same land of columns on the same ball, lit by one low sun from the side: every column throws a real shadow over its
// neighbours, which shortens and stretches as it sinks and rises, and what the sun does not reach is nearly black. Fewer of them
// move at once, and those further. Nothing is lit from inside.
struct Block2 { float4 position [[position]]; float2 face; bool top [[flat]]; uchar side [[flat]]; float own [[flat]], high [[flat]]; float2 walls [[flat]]; float3 ink [[flat]]; float sun [[flat]]; float4 near0 [[flat]], near1 [[flat]], near2 [[flat]]; };
/// The sun: which way along the ground it stands (x east, y south), how much of that lies across, and how steep it is.
constant float2 sun2Way = float2(1.0, 1.0); constant float sun2Slope = 0.36, sun2Rise = 0.70;
constant float sun2Climb = sun2Rise * 1.0628;   // a ray's rise for one column along the longer way
/// The twelve columns that can stand between any place on this one and the sun: how many along, how many across.
constant char2 sun2Cells[12] = { char2(0, 1), char2(1, 0), char2(1, 1), char2(2, 0), char2(2, 1), char2(2, 2), char2(3, 0), char2(3, 1), char2(3, 2), char2(4, 1), char2(4, 2), char2(5, 2) };
static float2 sun2Cell(int k) { float2 c = float2(sun2Cells[k]); return c * sun2Way; }
/// How high the column at `g` stands; `gone` is how far the land has run. Low notes lie at one side of the ball and high ones at the
/// other, in order, and a clump goes together. Each note is held against its own last second: what is steady lies low, what comes in stands up.
static float column2High(float2 g, float gone, S s) {
    float there = 1.0 - s.state.x, awake = there * smoothstep(0.0, 0.55, s.info.z); if (there < 0.002) return 0.0;
    float2 c = clump(g); float own = hash1(g + 3.0);
    float land = 5.0 * noise1(g * 0.085 + 5.0) + 2.6 * (hash1(c + 7.0) - 0.40) + 0.9 * (own - 0.5); land = floor((land - 2.4) * 2.0) * 0.5 * awake;
    float2 at = mix(g, c, 0.85) + float2(0.0, gone); float note = clamp((at.x + 12.0) / 58.0, 0.0, 1.0), x = 0.03 + 0.80 * note;
    float up = 9.0 * softStand(s, x); up = max(up, 6.0 * s.kick * (1.0 - smoothstep(0.0, 0.30, note)));
    return land + up * there * (0.60 + 0.40 * awake) * (0.12 + 1.30 * own * own * own * own);
}
VERT(wlBlocks2Vertex, Block2) {
    float gone = u.flow * 0.25, whole = floor(gone), step = blockSize / ballSize; int2 cell = int2(int(n) % blockWide - 20, int(n) / blockWide - 36); float2 g = float2(cell) - float2(0.0, whole), slip = float2(0.0, gone - whole);
    Ball o = ball(); float2 q = (float2(cell) + 0.5 + slip) * step; float3 mid = o.up * cos(q.y) + o.on * sin(q.y);
    float3 up = o.side * sin(q.x) + mid * cos(q.x), east = o.side * cos(q.x) - mid * sin(q.x), south = o.on * cos(q.y) - o.up * sin(q.y);
    float shape = u.size.x / u.size.y, fit = max(1.0, shape / 1.85); float2 slide = float2(max(shape, 1.5) - 1.7778 * fit, 1.0 - fit);
    Block2 r; r.position = float4(0, 0, -1, 1); r.face = 0; r.top = false; r.side = 0; r.own = 0; r.high = 0; r.walls = 0; r.ink = 0; r.sun = 0; r.near0 = r.near1 = r.near2 = -99.0;
    float facing = dot(up, -normalize(o.middle)); if (facing < 0.77) return r;
    float3 foot = o.middle + up * (ballSize - 5.0), tip = foot + up * 25.0; float2 a = (foot.xy * blockLens * fit / -foot.z + slide) / float2(shape, 1.0), b = (tip.xy * blockLens * fit / -tip.z + slide) / float2(shape, 1.0);
    if (any(min(a, b) > 1.12) || any(max(a, b) < -1.12)) return r;
    float share = smoothstep(0.77, 0.975, facing), h = column2High(g, gone, s) * share;
    uint face = v / 6, c6 = v % 6; float2 f = float2(c6 == 1 || c6 == 2 || c6 == 4 ? 1.0 : -1.0, c6 == 2 || c6 == 4 || c6 == 5 ? 1.0 : -1.0), by, corner; bool high = face == 0 || f.y > 0.0;
    if (face == 0) { by = float2(-1, 0); corner = f; }
    else if (face == 1) { by = float2(dot(foot, east) > 0.0 ? -1.0 : 1.0, 0.0); corner = float2(by.x, f.x); r.side = by.x < 0.0 ? 1 : 2; }
    else { by = float2(0.0, dot(foot, south) > 0.0 ? -1.0 : 1.0); corner = float2(f.x, by.y); r.side = by.y < 0.0 ? 3 : 4; }
    float2 k = (float2(cell + int2(corner * 0.5 + 0.5)) + slip) * step; float3 p = o.middle + (o.side * sin(k.x) + (o.up * cos(k.y) + o.on * sin(k.y)) * cos(k.x)) * (ballSize + (high ? h : -5.0));
    r.position = float4((slide.x * p.z - p.x * blockLens * fit) / shape, p.y * blockLens * fit - slide.y * p.z, (-p.z - 1.0) * 400.0 / 399.0, -p.z);
    r.face = float2(f.x, high ? f.y : 1.0 - (h + 5.0) / (0.5 * blockSize)); r.top = face == 0; r.high = h;
    // (What a face has all over is asked of its triangles' first corner alone.)
    if (c6 % 3 != 0) return r;
    r.own = hash1(g + float(face) * 7.0);
    r.walls = (float2(column2High(g + by, gone, s), column2High(g + float2(0, -1), gone, s)) * share - h) / (0.5 * blockSize);
    // (A side turned away from the sun has no need to know what stands before it.)
    if (face == 0 || (r.side == 1 || r.side == 2 ? by.x * sun2Way.x : by.y * sun2Way.y) > 0.0) { float over[12]; for (int e = 0; e < 12; e++) over[e] = (column2High(g + sun2Cell(e), gone, s) * share - h) / blockSize;
    r.near0 = float4(over[0], over[1], over[2], over[3]); r.near1 = float4(over[4], over[5], over[6], over[7]); r.near2 = float4(over[8], over[9], over[10], over[11]); }
    float3 tone = biome(g * blockSize, stops); tone.yz *= min(1.12, 0.150 / max(0.02, length(tone.yz))); r.ink = lit(tone, 0.59 + 0.016 * clamp(h, -3.0, 9.0)) * mix(0.25, 1.0, smoothstep(0.80, 0.99, facing));
    // Thin clouds go by between it and the sun, most of them when it is quiet.
    float2 cloud = g * 0.052 + float2(u.time * 0.050, -u.time * 0.021); r.sun = mix(1.0, mix(0.16, 1.12, smoothstep(0.34, 0.62, noise1(cloud) * 0.75 + noise1(cloud * 2.3 + 7.0) * 0.25)), 0.90 - 0.35 * smoothstep(0.0, 0.6, s.info.z)) * mix(0.70, 1.0, smoothstep(0.0, 0.55, s.info.z));
    return r;
}
FRAG(wlBlocks2Ground, WLSceneVertex) { return finish(ground(stops, at2(in.position, u)) * 0.50, in.position, u); }
/// How much of the sun reaches a place: `at` in the column (0...1 east, 0...1 south, and in columns up from its top), `wide` a pixel there.
static float sun2Reaches(float3 at, float wide, Block2 in) {
    float2 p = float2(sun2Way.x > 0.0 ? at.x : 1.0 - at.x, sun2Way.y > 0.0 ? at.y : 1.0 - at.y); float free = 1.0;
    for (int k = 0; k < 12; k++) {
        float high = k < 4 ? in.near0[k] : k < 8 ? in.near1[k - 4] : in.near2[k - 8]; if (high < at.z) continue;
        float2 c = float2(sun2Cells[k]), from = float2(c.x - p.x, (c.y - p.y) / sun2Slope), to = float2(c.x + 1.0 - p.x, (c.y + 1.0 - p.y) / sun2Slope);
        float in_ = max(max(from.x, from.y), 0.0), out = min(to.x, to.y), over = high - at.z - in_ * sun2Climb;
        // The sun has a width: a shadow is sharp at the foot of what throws it and softer far off.
        float soft = 0.045 * in_ + wide; free = min(free, 1.0 - smoothstep(-0.5 * soft, 2.5 * soft + 0.02, out - in_) * smoothstep(-0.5 * soft, soft + 0.005, over));
    }
    return free;
}
FRAG(wlBlocks2Fragment, Block2) {
    float4 edge = float4(1.0 - in.face, 1.0 + in.face), w = max(fwidth(in.face), 1e-4).xyxy, rim = clamp((min(0.07, edge + 0.5 * w) - max(0.0, edge - 0.5 * w)) / w, 0.0, 1.0);
    float3 sun = normalize(float3(sun2Way.x, sun2Climb, sun2Slope * sun2Way.y)), out = in.top ? float3(0, 1, 0) : in.side < 3 ? float3(in.side == 1 ? -1.0 : 1.0, 0, 0) : float3(0, 0, in.side == 3 ? -1.0 : 1.0), along = in.side == 1 || in.side == 2 ? float3(0, 0, 1) : float3(1, 0, 0), over = in.top ? float3(0, 0, 1) : float3(0, 1, 0);
    float air; // how much of the open sky a place sees
    if (in.top) { rim.zw *= 1.0 - smoothstep(0.0, 0.17, in.walls); float2 close = 1.0 - 0.70 * smoothstep(0.0, 3.9, in.walls) * exp(-0.9 * edge.zw); air = close.x * close.y; }
    else { rim.w = 0.0; air = mix(0.05, 0.75, smoothstep(-2.5, 4.0, -in.walls.x - edge.y)); }
    float2 stone = in.face * 0.5 + 0.5; float grain = 0.65 * hash1(floor(stone * 8.0) + in.own * 311.0) + 0.35 * hash1(floor(stone * 3.0) + in.own * 173.0) - 0.5, rough = 0.945 + 0.11 * in.own + 0.19 * grain * (1.0 - smoothstep(0.08, 0.25, max(w.x, w.y)));
    float all = min(1.0, rim.x + rim.y + rim.z + rim.w); float3 way = out; way += (rim.x - rim.z) * along * 0.8 + (rim.y - rim.w) * over * 0.8; way = normalize(way); float faces = max(0.0, dot(way, sun));
    float free = 0.0; if (faces > 0.0) { float3 at; float down = (1.0 - in.face.y) * -0.5; at = in.top ? float3(stone, 0.0) : in.side < 3 ? float3(in.side == 1 ? 0.0 : 1.0, stone.x, down) : float3(stone.x, in.side == 3 ? 0.0 : 1.0, down); free = sun2Reaches(at, 0.5 * max(w.x, w.y), in); }
    // Sun, a little of the sky in the album's second colour, and what the lit stone about it throws back.
    float3 sky = album(stops, 2.0, 0.60) * 0.085 + 0.018, warm = float3(1.0, 0.94, 0.85);
    float3 c = in.ink * rough * (warm * 2.9 * in.sun * faces * free * (in.top ? 1.0 : 0.62) + sky * air * (0.85 + 0.15 * all));
    return finish(c, in.position, u);
}

// MARK: - Soap Bubble

// --------------------------------------------------------------- bubbles
// Soap bubbles adrift in a dark room. Each mirrors the room twice, upright on the skin towards you and upside down on the one behind,
// and its colours are those of the film itself: how thick it is there, against each colour's wavelength, bent towards the album's.
/// The music as a level, of which the gaps between the notes are part (measured against two songs: of the voice the loudest few of its bands say
/// most, their mean very little, and a band held against its own last second less than the band itself). 0...1, and less in a quiet passage.
static float sudsLevel(S s, int from, int to, float hard, float low, float wide) { float v = 0.0, reach = 0.42 + 0.68 * s.info.z; for (int k = from; k < to; k++) v += pow(max(0.0, s.bands[k]), hard); v = pow(v / float(to - from), 1.0 / hard) / reach; return clamp((v - low) / wide, 0.0, 1.1) * mix(0.55, 1.0, smoothstep(0.05, 0.7, s.info.z)); }
static float sudsBass(S s) { return sudsLevel(s, 6, 19, 2.0, 0.40, 0.40); }
static float sudsVoice(S s) { return sudsLevel(s, 21, 45, 12.0, 0.54, 0.32); }
static float sudsHats(S s) { return sudsLevel(s, 56, 63, 6.0, 0.32, 0.45); }
/// One note's own: band `x` with its neighbours.
static float sudsNote(S s, float x) { int k = int(clamp(x, 0.0, 1.0) * 60.0); return sudsLevel(s, k, k + 4, 4.0, 0.36, 0.48); }
struct Suds { float4 at, way; };   // where it is, how large, the last snare it knows of; how it drifts, how long ago it burst (-1: it has not), 0 before it has been placed, then 1 to 2 while it comes into sight
constant int sudsAll = 13, sudsSmall = 5;   // the large one, which is the picture; four that keep well behind it; eight small far ones
constant float sudsFloor = -0.345;   // where the dark floor mirrors it
constant float3 sudsHome[5] = { float3(0.245, 0.055, 0.325), float3(-0.500, -0.130, 0.070), float3(0.775, 0.290, 0.050), float3(-0.230, 0.315, 0.034), float3(-0.715, 0.205, 0.024) };
kernel void wlBubbleStep(device Suds *all [[buffer(0)]], constant Plate &plate [[buffer(1)]], S s [[buffer(3)]], uint n [[thread_position_in_grid]]) {
    if (n >= uint(sudsAll)) return; Suds b = all[n]; float f = float(n), t = s.info.w, dt = plate.step, own = hash1(float2(f, 3.0)); bool fresh = b.way.w < 0.5;
    if (int(n) < sudsSmall) {
        float3 home = sudsHome[n]; float loud = n == 0 ? sudsBass(s) : sudsNote(s, 0.16 + 0.20 * f);
        float2 to = home.xy + float2(0.055 * sin(t * (0.23 + 0.05 * own) + f * 2.1) + 0.02 * sin(t * 0.61 + f), 0.045 * sin(t * (0.29 - 0.04 * own) + f * 1.3) + 0.012 * sin(t * 0.83 + f * 3.0)) * (n == 0 ? 0.62 : 1.3); if (fresh) { b.at = float4(to, home.z, 60.0); b.way = float4(0, 0, -1, 1); }
        b.way.xy += ((to - b.at.xy) * 2.0 - b.way.xy * 2.4) * dt; b.at.xy += b.way.xy * dt; b.at.z += (home.z * (0.965 + (n == 0 ? 0.13 : 0.16) * loud) - b.at.z) * min(1.0, dt * 14.0);
    } else {
        // The small ones go with the air; a snare bursts one now and then, and another drifts in for it.
        float age = s.hits[8].x; bool struck = age + 0.015 < b.at.w && age < 0.3 && s.hits[8].y > 0.05; b.at.w = age;
        if (b.way.z >= 0.0) { b.way.z += dt; if (b.way.z > 1.1) fresh = true; } else if (struck && !fresh && abs(b.at.x) < 0.8 && b.at.y < 0.45 && b.way.w > 1.9 && fract(s.hits[8].w * 41.0 + f * 0.6180) < 0.045) b.way.z = 0.0;   // (never above the picture: only its drops would be seen)
        if (b.at.x < -1.25 || b.at.x > 1.25 || b.at.y > 0.62 || b.at.y < -0.40) fresh = true;
        if (fresh) { bool first = b.way.w < 0.5; float r = hash1(float2(f + 0.37, float(plate.tick % 9973))), q = fract(r * 57.0); b.at.xy = first ? float2(r * 2.0 - 1.0, q * 0.8 - 0.30) : r < 0.6 ? float2(q * 1.9 - 0.95, -0.32) : float2(q < 0.5 ? -1.1 : 1.1, r - 0.7); b.at.z = 0.006 + 0.014 * pow(fract(r * 91.0), 1.6); b.way = float4(0.0, 0.0, -1.0, first ? 2.0 : 1.0); b.at.w = age; } b.way.w = min(2.0, b.way.w + dt * 0.7);
        float2 air = float2(0.030 * sin(b.at.y * 5.0 + t * 0.31 + f) + 0.018 * sin(t * 0.17 + f * 2.0), 0.030 + 0.020 * sin(b.at.x * 4.0 - t * 0.23 + f * 1.7)) * (0.6 + 0.9 * own); b.way.xy += (air - b.way.xy) * min(1.0, dt * 1.5); if (b.way.z < 0.0) b.at.xy += b.way.xy * dt;
    }
    all[n] = b;
}
/// From the scene's own units to the screen: spread out on a wide one, drawn in on a vertical one.
static float4 sudsPlace(float3 b, thread float &size, U u) { float shape = u.size.x / u.size.y, fit = min(1.0, 0.30 + 0.70 * shape / 1.5), wide = 1.0 + 0.55 * max(0.0, shape / 1.7778 - 1.0); size = b.z * min(fit, max(0.42, shape / 1.5)); float2 p = float2((b.x - 0.10 * (1.0 - fit)) * wide * min(1.0, shape / 1.6), b.y); return float4(p * float2(2.0 / shape, 2.0), 0.0, 1.0); }
static float sudsHash(float3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
static float sudsNoise(float3 p) { float3 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(mix(sudsHash(i), sudsHash(i + float3(1, 0, 0)), f.x), mix(sudsHash(i + float3(0, 1, 0)), sudsHash(i + float3(1, 1, 0)), f.x), f.y), mix(mix(sudsHash(i + float3(0, 0, 1)), sudsHash(i + float3(1, 0, 1)), f.x), mix(sudsHash(i + float3(0, 1, 1)), sudsHash(i + float3(1, 1, 1)), f.x), f.y), f.z); }
/// The window is the voice, wherever its light falls: in the haze, on the floor and twice in every bubble. The lamp is the chords, the door ajar the snare.
struct SudsLamps { float3 window, lamp, door; };
/// `keeps`: how much of the sound they show; the room only some of it, the bubbles all.
static SudsLamps sudsLamps(Stops stops, S s, float keeps = 1.0) { SudsLamps l; l.window = mix(album(stops, 1.0, 0.86), float3(1.0), 0.25) * mix(1.02, 0.66 + 1.20 * sudsVoice(s), keeps); l.lamp = album(stops, 0.0, 0.72) * mix(0.95, 0.6 + 1.3 * s.pad, keeps); l.door = album(stops, 2.0, 0.66) * mix(0.80, 0.65 + 1.6 * s.snare, keeps); return l; }
/// (Nothing slopes towards you at the very edge.)
static float3 sudsSkin(float3 at, float3 slope) { slope.z *= smoothstep(0.0, 0.55, abs(at.z)); return normalize(at - slope); }
constexpr sampler sudsRoom(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge);
/// The room in direction `r`, z towards the eye.
static float3 sudsSeen(texture2d<float> room, float3 r, float lod, SudsLamps l) { float2 at = float2(0.5 + atan2(r.x, -r.z) / 6.2831853, acos(clamp(r.y, -1.0, 1.0)) / 3.1415927); float3 v = room.sample(sudsRoom, at, level(lod)).rgb; v *= v; return l.window * (v.r * 1.20 + 1.20 * v.r * v.r) + l.lamp * 3.6 * v.g + l.door * 2.7 * v.b; }
/// Where `p` lies in the picture of the corner behind them: its floor stays where it is, whatever the screen.
static float2 sudsCorner(float2 p, U u) { float shape = u.size.x / u.size.y, big = max(1.0, shape / 1.7778); return float2(0.5 + (p.x + 0.10 * (1.0 - min(1.0, 0.30 + 0.70 * shape / 1.5))) / (1.7778 * big), 0.5 - (sudsFloor + (p.y - sudsFloor) / big)); }
constexpr sampler sudsWall(filter::linear, mip_filter::linear, address::clamp_to_edge);
fragment half4 wlBubblesBackground(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> corner [[texture(1)]]) {
    float2 p = at2(in.position, u); SudsLamps l = sudsLamps(stops, s, 0.35); float t = u.flow; float2 at = sudsCorner(p, u); float3 v = corner.sample(sudsWall, at).rgb; v *= v;
    // The haze drifts through the light, and the light through the haze: a cloud goes by outside.
    float haze = 0.45 + 1.10 * layers<3>(p * float2(2.4, 3.0) + float2(-t * 0.13, t * 0.09)) + 0.55 * (layers<2>(p * 1.1 + float2(t * 0.08, 3.0)) - 0.4), air = mix(haze, 1.0, smoothstep(0.35, 0.6, v.r)), cloud = 0.80 + 0.30 * sin(p.x * 1.6 - p.y * 1.1 - t * 0.35);
    float3 c = l.window * (0.36 * min(v.r, 0.35) + 0.24 * max(0.0, v.r - 0.35)) * air * cloud + l.lamp * v.g * 0.026 ; return finish(c, in.position, u);
}
struct SudsOut { float4 position [[position]]; float2 q; float2 mid [[flat]]; float size [[flat]], blur [[flat]], there [[flat]], under [[flat]]; int n [[flat]]; float4 low [[flat]], middle [[flat]], high [[flat]]; };
vertex SudsOut wlBubbleVertex(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]], const device Suds *all [[buffer(4)]]) {
    // The large one's image in the floor first, then the far ones, and it last.
    bool under = n == 0; int k = under ? 0 : sudsAll - int(n); Suds b = all[k]; SudsOut o; float size; if (under) b.at.y = 2.0 * sudsFloor - b.at.y; float4 at = sudsPlace(b.at.xyz, size, u); float2 c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : -1.0) * 1.30;
    float shape = u.size.x / u.size.y; o.position = at + float4(c * size * float2(2.0 / shape, 2.0), 0, 0); o.q = under ? float2(c.x, -c.y) : c; o.mid = b.at.xy; o.size = size; o.n = k; o.under = under ? 1.0 : 0.0; for (int j = 0; j < 4; j++) { float x = float(j); o.low[j] = sudsNote(s, 0.06 + 0.070 * x); o.middle[j] = sudsNote(s, 0.340 + 0.070 * x); o.high[j] = sudsNote(s, 0.620 + 0.075 * x); } o.blur = under ? 0.22 : k >= sudsSmall ? 0.12 + 0.14 * hash1(float2(float(k), 9.0)) : k == 0 ? 0.0 : 0.03; o.there = b.way.z >= 0.0 ? 0.0 : k >= sudsSmall ? smoothstep(1.0, 2.0, b.way.w) : 1.0; if (o.there <= 0.0) o.position = float4(-9, -9, 0, 1); return o;
}
/// How far the skin stands out at `d`, and which way it slopes there.
static float sudsWave(float3 d, int n, float t, S s, thread float3 &slope) {
    float f = float(n), h = 0.0; slope = 0.0; float loud = n == 0 ? sudsBass(s) : sudsNote(s, 0.16 + 0.20 * f);
    float3 w0 = float3(1.9, 1.1, 0.6), w1 = float3(-1.3, 2.4, 1.5), w2 = float3(2.6, -1.9, 2.9); float a0 = 0.006 + 0.030 * loud, a1 = 0.005 + 0.012 * loud, a2 = 0.005 + 0.007 * loud;
    float p0 = dot(d, w0) + t * 1.5 + f * 2.0, p1 = dot(d, w1) - t * 1.9 + f, p2 = dot(d, w2) + t * 2.7 + f * 3.0; h = a0 * sin(p0) + a1 * sin(p1) + a2 * sin(p2); slope = a0 * cos(p0) * w0 + a1 * cos(p1) * w1 + a2 * cos(p2) * w2;
    // A kick runs a quiver over the large one, a snare over the middle ones; and the whole of it rings after.
    int from = n == 0 ? 0 : 8; for (int k = from; k < from + 3; k++) { float4 e = s.hits[k]; if (e.x > 1.3 || e.y <= 0.0) continue; float3 c = normalize(float3(fract(e.w * 17.3) * 2.0 - 1.0, -0.9 + 1.2 * fract(e.w * 7.9), 0.9)); float x = clamp(dot(d, c), -0.9995, 0.9995), a = acos(x), g = a - 4.6 * e.x, env = 0.021 * e.y * exp(-g * g * 5.0) * exp(-e.x * 2.6) * smoothstep(0.0, 0.05, e.x), q = g * 13.0;
        h += env * sin(q); slope += env * (13.0 * cos(q) - 10.0 * g * sin(q)) * (d * x - c) / sqrt(1.0 - x * x); float ring = 0.055 * e.y * sin(e.x * 17.0) * exp(-e.x * 3.4); h += ring * (1.5 * d.y * d.y - 0.5); slope += float3(0.0, 3.0 * ring * d.y, 0.0); }
    slope -= d * dot(slope, d); return h;
}
/// How thick the film is at `d` (in millionths of a millimetre): thin at the top, where it has run down, and stirred everywhere.
/// How far the last kick has pushed the film together at `d`: it runs over it with the quiver.
static float sudsPush(float3 d, S s) { float g = 0.0; for (int k = 0; k < 3; k++) { float4 e = s.hits[k]; if (e.x > 1.3 || e.y <= 0.0) continue; float3 c = normalize(float3(fract(e.w * 17.3) * 2.0 - 1.0, -0.9 + 1.2 * fract(e.w * 7.9), 0.9)); float a = acos(clamp(dot(d, c), -0.9995, 0.9995)) - 4.6 * e.x; g += e.y * exp(-a * a * 9.0) * exp(-e.x * 2.2); } return g; }
static float sudsThick(float3 d, float seed, float t, float fine) {
    // (One far off shows only broad bands; finer ones made it a speckled coin.)
    if (fine <= 0.0) return 40.0 + 330.0 * pow(0.5 - 0.5 * d.y, 1.2) + 60.0 * sin(d.x * 1.7 + d.y * 2.3 + t * 0.4 + seed * 2.0) * (0.5 - 0.5 * d.y);
    d.xz = turn2(d.xz, t * 0.10 + seed * 3.0); float3 p = d * float3(1.5, 2.6, 1.5) + seed * 13.0; float a = sudsNoise(p + float3(0, t * 0.16, 0)), b = sudsNoise(p * 1.3 + float3(4.1, t * 0.12, -2.0 + a)); float3 q = p * 1.25 + float3(b * 2.4 - t * 0.05, a * 1.5 + t * 0.15, (a - b) * 1.9); float c = sudsNoise(q), e = sudsNoise(q * 2.3 + 7.0), g = sudsNoise(q * 5.1 + c * 1.5);
    float low = 0.5 - 0.5 * d.y, stir = (c - 0.5) + fine * (0.42 * (e - 0.5) + 0.16 * (g - 0.5)); return max(5.0, 1000.0 * pow(low, 1.12) * (0.92 + 0.12 * sin(t * 0.07 + seed * 5.0)) + 620.0 * (0.4 + 0.6 * fine) * stir * smoothstep(0.02, 0.34, low) + 6.0);
}
/// What such a film sends back of each colour, `ci` being how squarely one looks at it.
static float3 sudsFilm(float thick, float ci, Stops stops) {
    float ct = sqrt(1.0 - (1.0 - ci * ci) / 1.769), rs = (ci - 1.33 * ct) / (ci + 1.33 * ct), rp = (1.33 * ci - ct) / (1.33 * ci + ct), F = 0.5 * (rs * rs + rp * rp); float3 phase = 6.2831853 * 1.33 * thick * ct / float3(635.0, 535.0, 455.0);
    float3 s2 = 0.5 - 0.5 * cos(2.0 * phase) * exp(-phase * phase * 0.0045); float all = dot(s2, float3(0.3, 0.5, 0.2)); float3 own = album(stops, thick * ct / 190.0, 0.74); own *= all / max(0.05, dot(own, float3(0.3, 0.5, 0.2))); s2 = mix(s2, own, 0.50); return 4.0 * F * s2 / ((1.0 - F) * (1.0 - F) + 4.0 * F * s2);
}
/// How loud the film's own note is at height `y` of it: low ones at the foot, high ones at the top.
static float sudsBand(SudsOut in, float y) { float x = clamp(5.5 + 5.9 * y, 0.0, 10.999); int k = int(x); float f = smoothstep(0.0, 1.0, x - float(k)); float a = k < 4 ? in.low[k] : k < 8 ? in.middle[k - 4] : in.high[k - 8]; k++; float b = k < 4 ? in.low[k] : k < 8 ? in.middle[k - 4] : in.high[k - 8]; return mix(a, b, f); }
/// Small flames on a shelf behind you: the hats.
static float sudsFlames(float3 r, S s, float wide) { float g = 0.0; for (int k = 16; k < 20; k++) { float4 e = s.hits[k]; if (e.x > 0.5 || e.y <= 0.0) continue; for (int j = 0; j < 2; j++) { float a = float(int(fract(e.w * 7.0 + float(j) * 0.41) * 7.0)); float3 d = normalize(float3(0.10 + 0.13 * a + 0.05 * sin(a * 5.0), -0.16 + 0.05 * sin(a * 3.0), 0.62)); g += e.y * smoothstep(0.0, 0.03, e.x) * exp(-e.x * 8.0) * exp((dot(r, d) - 1.0) * wide); } } return g; }
fragment half4 wlBubbleFragment(SudsOut in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> room [[texture(0)]]) {
    float t = u.flow * 1.15, seed = float(in.n), r = length(in.q); float2 way = in.q / max(r, 1e-4); float3 slope; float px = 1.0 / (in.size * tall(u)), out = 1.0 + (in.n < sudsSmall ? sudsWave(float3(way, 0.0), in.n, t, s, slope) : 0.0), rho = r / out, soft = max(in.blur, 1.2 * px);
    float a = smoothstep(1.0 + 0.5 * soft, 1.0 - 0.5 * soft, rho); if (a <= 0.0) discard_fragment(); rho = min(rho / (1.0 + 0.62 * in.blur), 0.9985); float z = sqrt(1.0 - rho * rho);
    float3 near = float3(way * rho, z), far = float3(way * rho, -z), n1 = near, n2 = far; if (in.n < sudsSmall) { sudsWave(near, in.n, t, s, slope); n1 = sudsSkin(near, slope); sudsWave(far, in.n, t, s, slope); n2 = sudsSkin(far, slope); }
    // Both skins, each with the room in it. (A bubble that has drifted sees it from there.)
    float3 r1 = float3(0, 0, -1) + 2.0 * n1.z * n1, r2 = float3(0, 0, -1) + 2.0 * n2.z * n2, off = float3(in.mid * float2(0.30, 0.25), 0.0); r1 = normalize(r1 + off); r2 = normalize(r2 + off); SudsLamps l = sudsLamps(stops, s);
    bool small = in.n >= sudsSmall; float lod = max(0.0, log2(652.0 * px / max(z, 0.10))) + min(4.5, in.blur * (small ? 4.0 : 13.0)), wide = small ? 300.0 : 5000.0, fine = small ? 0.0 : (1.0 - smoothstep(0.05, 0.4, in.blur)) * (0.15 + 0.85 * smoothstep(0.04, 0.24, in.size)); float k1 = in.n == 0 ? sudsPush(near, s) : 0.0, k2 = in.n == 0 ? sudsPush(far, s) : 0.0; float3 f1 = sudsFilm(sudsThick(near, seed, t, fine) * (1.0 + 0.55 * k1), max(0.02, abs(n1.z)), stops), f2 = sudsFilm(sudsThick(far, seed, t, fine) * (1.0 + 0.55 * k2), max(0.02, abs(n2.z)), stops);
    float3 e1 = sudsSeen(room, r1, lod, l) + (l.window + 0.4) * 16.0 * sudsFlames(r1, s, wide), e2 = sudsSeen(room, r2, lod, l) + (l.window + 0.4) * 16.0 * sudsFlames(r2, s, wide);
    // (Where it sends all of it back, at the very rim, that is the dark wall behind it.)
    float rim = dot(f1, float3(0.333)); float note = 0.22 + 1.08 * sudsBand(in, near.y + 0.10 * sin(near.x * 3.0 + t * 0.6)); float3 c = (e1 * f1 * (note + 1.5 * k1) + e2 * f2 * (1.0 - f1) * (1.0 - f1) * (note + 1.5 * k2)) * 13.0 / (1.0 + 7.0 * rim); float over = 1.0 - (1.0 - dot(f1, float3(0.333))) * (1.0 - dot(f2, float3(0.333)));
    // (Towards the edge it mirrors the dark behind it, so that only a thin line of light is left there; and its middle is clearer.)
    if (in.n < sudsSmall) c *= (1.0 - 0.72 * smoothstep(0.925, 0.985, r / out)) * mix(0.78, 1.0, smoothstep(0.10, 0.75, rho));
    c += (l.door * 0.30 + l.window * 0.12) * smoothstep(0.988, 0.999, r / out) * (0.22 + 1.2 * way.x * way.x * way.x * way.x) * fine;
    if (small) c = c * 0.45 + (l.window * 0.035 + l.door * 0.02) * smoothstep(0.78, 1.0, r / out) * smoothstep(1.04, 0.98, r / out); else if (in.n > 0) c *= 0.62;
    // In the floor it is dim, and the dimmer the further down.
    if (in.under > 0.5) { float2 p = at2(in.position, u); float deep = max(0.0, sudsFloor - p.y); c *= 0.42 * exp(-deep * 5.5) * smoothstep(0.0, 0.03, deep) * (0.65 + 0.7 * noise1(p * float2(9.0, 120.0))); over *= 0.3; } half4 o = finish(c, in.position, u); a *= in.there; return half4(o.rgb * half(a), half(a * over));
}
struct SudsDrop { float4 position [[position]]; float2 q; float light [[flat]]; };
/// What is left of one that burst: a little spray, most of it to one side, that falls and is gone in a third of a second.
vertex SudsDrop wlBubbleDrops(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], const device Suds *all [[buffer(4)]]) {
    Suds b = all[sudsSmall + int(n) / 12]; SudsDrop o; o.position = float4(-9, -9, 0, 1); o.q = 0; o.light = 0; float t = b.way.z; if (t < 0.0 || t > 0.36) return o; float2 h = hash2(float2(float(n) * 1.7, b.at.x * 37.0)), g = hash2(h * 61.0 + 3.0); float a = hash1(b.at.yx * 53.0) * 6.2831853 + 2.6 * (h.x - 0.5) + 3.4 * (g.x - 0.5), size, held; float4 at = sudsPlace(b.at.xyz, size, u);
    t += 0.012 - 0.045 * g.y; if (t < 0.0) return o; float ends = 0.12 + 0.19 * g.x * h.y + 0.05 * g.y; float2 p = float2(cos(a), sin(a)) * size * (0.35 + 0.60 * sqrt(g.y) + (0.4 + 3.4 * h.y * h.y) * (1.0 - exp(-t * 9.0))) - float2(0.0, 0.95 * t * t);
    // (One behind the large bubble leaves nothing before it.)
    float4 big = sudsPlace(all[0].at.xyz, held, u); float shape = u.size.x / u.size.y; float2 away = (at.xy - big.xy) * float2(shape, 1.0) * 0.5 + p;
    float2 c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : -1.0); float drop = 0.0006 + 0.0011 * h.x * h.x + size * 0.02 * g.x;
    o.position = at + float4((p + c * drop) * float2(2.0 / shape, 2.0), 0, 0); o.q = c; o.light = smoothstep(ends, ends * 0.45, t) * (0.35 + 0.65 * g.x) * smoothstep(1.0, 1.1, length(away) / held); return o;
}
fragment half4 wlBubbleDropsFragment(SudsDrop in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) { float r = length(in.q), a = smoothstep(1.0, 0.7, r) * in.light; SudsLamps l = sudsLamps(stops, s); float spot = exp(-dot(in.q - float2(-0.35, 0.3), in.q - float2(-0.35, 0.3)) * 9.0); half4 o = finish(l.window * (0.05 + 1.6 * spot) + l.lamp * 0.25 * smoothstep(0.3, 0.9, in.q.x), in.position, u); return half4(o.rgb * half(a), half(a * 0.5)); }
/// Dust in the light.
struct SudsMote { float4 position [[position]]; float2 q, at [[flat]]; float light [[flat]]; };
vertex SudsMote wlBubbleDust(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]]) {
    float2 h = hash2(float2(float(n) * 1.3, 11.0)), k = hash2(h * 71.0 + 2.0); float t = u.flow, shape = u.size.x / u.size.y; float2 p = float2((fract(h.x + t * (0.004 + 0.012 * k.x)) - 0.5) * 2.2 + 0.03 * sin(t * (0.3 + k.y) + h.y * 40.0), (fract(h.y - t * (0.006 + 0.012 * k.y)) - 0.5) * 1.1 + 0.02 * sin(t * (0.4 + k.x) + h.x * 50.0));
    float size = 0.0010 + 0.0034 * k.x * k.x * k.x; float2 c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : -1.0); SudsMote o; o.position = float4((p + c * size) * float2(2.0 / shape, 2.0), 0, 1); o.q = c; o.at = sudsCorner(p, u);
    // (The high notes light them.)
    o.light = (0.25 + 0.75 * k.y) * (0.45 + 0.55 * sin(t * (0.7 + 1.5 * k.x) + h.x * 30.0)) * (0.30 + 2.8 * sudsHats(s)) * (0.0016 / size); if (p.y < sudsFloor || o.light < 0.01) o.position = float4(-9, -9, 0, 1); return o;
}
fragment half4 wlBubbleDustFragment(SudsMote in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> corner [[texture(1)]]) {
    float a = smoothstep(1.0, 0.35, length(in.q)), v = corner.sample(sudsWall, in.at, level(1.0)).r; half4 o = finish(sudsLamps(stops, s).window * in.light * smoothstep(0.02, 0.16, v * v) * 0.9, in.position, u); return half4(o.rgb * half(a), 0.0h);
}

// MARK: - Speakers

// -------------------------------------------------------------- speakers
// One stack of loudspeakers in a dark, hazy room, photographed once for every lamp, and for the three that rake it twice:
// with all the cones out and all of them in. The stack is the song from the bottom up: the big cones stand out as far
// as the bass is loud, the row over them as the voice, then the middle ones, and the small ones on top glint with the
// highs. The light on a cone is mixed from the two pictures, each moved along to where the cone is.
struct SpkDriver { float kind, band, own; float2 at, move, reach; float3 place; };   // 0 woofer, 1 middle, 2 horn, 3 tweeter
//<table
constant int spkCount = 17;
constant SpkDriver spkDrivers[17] = {
    { 0.0, 0.100, 0.000, {0.50092, 0.70071}, {-0.00914, 0.00136}, {0.0599, 0.1261}, {-0.464, 0.467, 0.372} },
    { 0.0, 0.100, 0.618, {0.66256, 0.70894}, {-0.00804, 0.00155}, {0.0681, 0.1354}, {0.464, 0.467, 0.372} },
    { 0.0, 0.100, 0.236, {0.46627, 0.45660}, {-0.00545, -0.00087}, {0.0296, 0.0633}, {-0.671, 1.199, 0.190} },
    { 0.0, 0.100, 0.854, {0.53618, 0.45234}, {-0.00515, -0.00093}, {0.0315, 0.0653}, {-0.241, 1.199, 0.190} },
    { 0.0, 0.100, 0.472, {0.62234, 0.44694}, {-0.00451, -0.00102}, {0.0345, 0.0679}, {0.257, 1.199, 0.190} },
    { 0.0, 0.100, 0.090, {0.70375, 0.44222}, {-0.00405, -0.00109}, {0.0368, 0.0702}, {0.687, 1.199, 0.190} },
    { 1.0, 0.440, 0.708, {0.45404, 0.30183}, {-0.00233, -0.00085}, {0.0186, 0.0390}, {-0.745, 1.670, 0.118} },
    { 1.0, 0.530, 0.326, {0.49933, 0.29618}, {-0.00224, -0.00088}, {0.0193, 0.0398}, {-0.465, 1.670, 0.118} },
    { 2.0, 0.550, 0.944, {0.58065, 0.28562}, {-0.00073, -0.00031}, {0.0431, 0.0877}, {0.015, 1.670, 0.250} },
    { 1.0, 0.620, 0.562, {0.66726, 0.27400}, {-0.00189, -0.00102}, {0.0222, 0.0428}, {0.495, 1.670, 0.118} },
    { 1.0, 0.710, 0.180, {0.72153, 0.26712}, {-0.00176, -0.00106}, {0.0232, 0.0438}, {0.775, 1.670, 0.118} },
    { 3.0, 0.900, 0.798, {0.49049, 0.19476}, {-0.00044, -0.00025}, {0.0110, 0.0222}, {-0.510, 1.973, 0.066} },
    { 3.0, 0.900, 0.416, {0.51752, 0.19056}, {-0.00043, -0.00026}, {0.0112, 0.0225}, {-0.350, 1.973, 0.066} },
    { 3.0, 0.900, 0.034, {0.54514, 0.18627}, {-0.00042, -0.00026}, {0.0115, 0.0227}, {-0.190, 1.973, 0.066} },
    { 3.0, 0.900, 0.652, {0.60330, 0.17280}, {-0.00049, -0.00026}, {0.0127, 0.0260}, {0.135, 1.985, 0.074} },
    { 3.0, 0.900, 0.271, {0.65081, 0.16311}, {-0.00048, -0.00027}, {0.0133, 0.0266}, {0.405, 1.985, 0.074} },
    { 3.0, 0.900, 0.889, {0.62613, 0.16765}, {-0.00048, -0.00026}, {0.0070, 0.0142}, {0.270, 1.985, 0.040} },
};
constant float3x3 spkWall = float3x3(float3(7.51934, 0.45391, 0.56739), float3(0.00000, -3.76948, 0.00000), float3(-4.29882, 3.01981, 1.0));
constant float4 spkCamX = float4(2.27956, 1.32942, -0.00000, 0.95742), spkCamY = float4(0.08956, -0.15357, 4.69136, -4.93999), spkCamW = float4(-0.50378, 0.86383, 0.00000, 6.67633);
//table>

struct SpkView { float2 scale, mid; };
/// The picture fills the screen; what does not fit is cut off round the stack. (On an upright one it goes on above and below: haze and floor.)
static SpkView spkView(U u) {
    float wide = u.size.x / u.size.y, own = 16.0 / 9.0; SpkView v; v.scale = wide > own ? float2(1.0, own / wide) : float2(max(wide / own, 0.42), max(1.0, 0.42 * own / wide));
    v.mid = float2(clamp(0.605, 0.5 * v.scale.x, 1.0 - 0.5 * v.scale.x), v.scale.y > 1.0 ? 1.0 - 0.5 * v.scale.y : clamp(0.53, 0.5 * v.scale.y, 1.0 - 0.5 * v.scale.y)); return v;
}
struct SpkSound { float bass, voice, highs, kick; };
static SpkSound spkHear(S s) {
    SpkSound h; h.bass = 0.0; h.voice = 0.0; h.highs = 0.0; h.kick = 0.0;
    for (int k = 2; k < 12; k++) h.bass += s.bands[k] * 0.1; for (int k = 20; k < 44; k++) h.voice += s.bands[k] / 24.0; for (int k = 50; k < 64; k++) h.highs += s.bands[k] / 14.0;
    for (int k = 0; k < 3; k++) { float4 e = s.hits[k]; if (e.x < 0.6) h.kick = max(h.kick, e.y * exp(-e.x * 6.5)); }
    h.kick *= 1.0 - s.state.y; h.voice = 0.55 * h.voice + 0.45 * sungNow(s); return h;
}
/// How far out a cone stands, -1 (in) to 1 (out): the level of its own part of the sound, and on a kick the big ones are thrown.
static float spkPush(int n, U u, S s, SpkSound h) {
    SpkDriver d = spkDrivers[n]; float still = 0.75 * sin(u.flow * (0.95 + 0.5 * d.own) + d.own * 6.283), x;
    if (d.kind < 0.5 && d.place.y < 0.9) { x = -1.05 + 2.0 * h.bass; for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x < 0.9 && e.y > 0.0) x += e.y * 0.75 * sin(e.x * 23.0) * exp(-e.x * 6.0); } }
    else if (d.kind < 0.5) x = -0.95 + 2.1 * h.voice + 0.12 * h.voice * sin(u.time * 34.0 + d.own * 6.283);
    else if (d.kind < 2.5) x = -0.8 + 2.0 * bandAt(s, d.band);
    else x = -0.8 + 1.9 * h.highs;
    return clamp(mix(x, still, s.state.y), -1.0, 1.0);
}
/// A lamp's pool on the front of the stack (metres), soft at its edge.
static float spkPool(float2 w, float2 at, float2 size) { float2 d = (w - at) / size; return 1.0 / (1.0 + pow(dot(d, d), 2.0)); }
/// A coloured filter before a lamp: stronger than the cover's own colour, or a lamp in it looks like daylight.
static float3 spkGel(float3 c) { float g = dot(c, float3(0.2126, 0.7152, 0.0722)); return max(0.0, mix(float3(g), c, 1.35)); }
/// A black and white cover has no colour to give its lamps: they are two whites then, one as warm as a bulb and one as cool as a window.
static float3 spkWhites(float3 c, float cool, Stops stops) {
    float much = 0.0; for (int k = 0; k < 5; k++) much += 0.2 * length(stops[k].yz); float g = dot(c, float3(0.2126, 0.7152, 0.0722)); return mix(c, g * mix(float3(1.42, 0.92, 0.50), float3(0.62, 1.00, 1.55), cool), smoothstep(0.030, 0.010, much));
}
struct SpkLamps { float3 left, right, low, back; };
static SpkLamps spkLamps(U u, Stops stops, S s, SpkSound h) {
    SpkLamps l; float f = u.flow, rest = s.state.y;
    l.left = spkWhites(spkGel(album(stops, 0.0, 0.66)), 1.0, stops) * (0.52 + 2.55 * h.voice + 0.46 * rest * sin(f * 1.25)); l.right = spkWhites(spkGel(album(stops, 2.0, 0.64)), 0.0, stops) * (0.58 + 2.05 * h.highs + 0.48 * rest * sin(f * 1.05 + 2.0));
    l.low = spkWhites(spkGel(album(stops, 4.0, 0.64)), 0.5, stops) * (0.07 + 0.24 * h.bass + 0.10 * rest * sin(f * 0.9 + 4.0)); l.back = spkWhites(spkGel(album(stops, 3.4, 0.62)), 0.15, stops) * (0.22 + 0.62 * h.bass + 0.75 * h.kick + 0.18 * rest * sin(f * 0.90 + 1.0)); return l;
}
struct SpkInk { float4 position [[position]]; float4 heard [[flat]]; float3 left [[flat]]; float3 right [[flat]]; float3 low [[flat]]; float3 back [[flat]]; };
VERT(wlSpeakersVertex, SpkInk) {   // (What is the same all over the picture is worked out three times, not a million.)
    float2 corner = float2(float((v << 1) & 2), float(v & 2)); SpkInk o; o.position = float4(corner * 2.0 - 1.0, 0.0, 1.0); SpkSound h = spkHear(s); SpkLamps l = spkLamps(u, stops, s, h);
    o.heard = float4(h.bass, h.voice, h.highs, h.kick); o.left = l.left; o.right = l.right; o.low = l.low; o.back = l.back; return o;
}
fragment half4 wlSpeakersBackground(SpkInk in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> outs [[texture(0)]],
                                    texture2d<float> ins [[texture(1)]], texture2d<float> more [[texture(2)]], texture2d<float> air [[texture(3)]], texture2d<float> parts [[texture(4)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge), whole(filter::nearest, address::clamp_to_edge);
    float2 q = in.position.xy / u.pixelScale / u.size; SpkView view = spkView(u); float2 uv = (q - 0.5) * view.scale + view.mid, px = dfdx(uv), py = dfdy(uv); SpkSound h = { in.heard.x, in.heard.y, in.heard.z, in.heard.w }; float f = u.flow;
    int n = int(parts.sample(whole, uv, level(0)).r * 255.0 / 4.0 + 0.5) - 1; float t = 0.5, w = 0.0; float2 move = 0.0; float kind = -1.0, own = 0.0;
    if (n >= 0 && n < spkCount) { SpkDriver d = spkDrivers[n]; kind = d.kind; own = d.own; move = d.move; float2 own_ = parts.sample(fine, uv, level(0)).gb; t = mix(0.5, 0.5 + 0.5 * spkPush(n, u, s, h), own_.y); w = parts.sample(fine, uv - move * (t - 0.5) * own_.x, level(0)).g; }
    float3 a = outs.sample(fine, uv + move * (1.0 - t) * w, gradient2d(px, py)).rgb, b = ins.sample(fine, uv - move * t * w, gradient2d(px, py)).rgb, c = more.sample(fine, uv - move * (t - 0.5) * w, gradient2d(px, py)).rgb, z = air.sample(fine, uv, gradient2d(px, py)).rgb; a *= a; b *= b; c *= c; z *= z;
    float3 lamp = mix(b, a, t); lamp = pow(lamp, float3(1.62, 1.62, 1.50)) * float3(1.75, 1.75, 1.0); float3 g = spkWall * float3(uv, 1.0); float2 at = g.xy / g.z; at.y = abs(at.y);
    SpkLamps l = { in.left, in.right, in.low, in.back };
    // The two at the sides swing slowly over the stack.
    float3 o = l.left * lamp.r * (0.30 + 0.95 * spkPool(at, float2(-0.10 + 0.65 * sin(f * 0.36), 0.95 + 0.55 * sin(f * 0.27 + 1.0)), float2(0.95, 0.80))) + l.right * lamp.g * (0.30 + 0.95 * spkPool(at, float2(0.25 + 0.65 * sin(f * 0.31 + 2.2), 1.05 + 0.6 * sin(f * 0.39)), float2(0.85, 0.80))) + l.low * lamp.b;
    // Smoke drifts through what is lit of the air: the lamp behind goes with the bass, and every kick opens it.
    float2 e = float2(uv.x * 16.0 / 9.0, uv.y); float slow = layers<3>(e * float2(2.6, 3.4) + float2(f * 0.060, f * 0.035)), smoke = layers<4>(e * float2(5.0, 7.0) + 2.2 * slow + float2(-f * 0.10, f * 0.075)); smoke = 0.40 + 1.35 * smoothstep(0.25, 0.80, 0.45 * slow + 0.70 * smoke);
    float2 far = (e - float2(1.075, 0.52)) * float2(0.85, 1.0); float near = 1.0 / (1.0 + dot(far, far) * 7.5);
    o += l.back * pow(z.r, 1.6) * near * near * smoke * 1.0 + l.left * pow(z.g, 1.5) * smoke * 0.125 + l.right * pow(z.b, 1.5) * smoke * 0.095;
    o += album(stops, 1.0, 0.80) * c.g * 0.010;
    // The snare: a glance of light from above that runs over the stack and is gone.
    for (int k = 8; k < 11; k++) { float4 e = s.hits[k]; if (e.x > 0.6 || e.y <= 0.0) continue; float way = fract(e.w * 9.1) < 0.5 ? -1.0 : 1.0, x = way * (-0.9 + 4.2 * e.x); o += mix(album(stops, 1.0, 0.90), float3(1.0), 0.35) * c.r * e.y * 1.25 * exp(-pow((at.x - x) / 0.50, 2.0)) * exp(-e.x * 6.5); }
    // The small ones on top shine as loud as the highs are, and a hat makes them glint.
    if (kind > 1.5) o += mix(album(stops, 1.0, 0.92), float3(1.0), 0.4) * c.b * w * (kind > 2.5 ? 2.2 * h.highs * h.highs + 2.2 * glint(s, own, 0.6) : 0.7 * h.voice);
    return finish(o * 1.45, in.position, u);
}
// Dust: a hard kick throws the grains off the two big cones, and a little of it always hangs in the light.
static float4 spkSeen(float3 p, U u) {
    float4 q = float4(p, 1.0); float w = dot(spkCamW, q); float2 uv = 0.5 + 0.5 * float2(dot(spkCamX, q), -dot(spkCamY, q)) / w; SpkView v = spkView(u); uv = (uv - v.mid) / v.scale; return float4(uv.x * 2.0, -uv.y * 2.0, 0.5, w);
}
/// Dust: a soft round speck. (A point's size cannot be read in a fragment, so its softness comes from how fast `at` changes.)
fragment half4 wlMoteFragment(Dot in [[stage_in]], float2 at [[point_coord]], U u [[buffer(0)]]) {
    float d = length(at - 0.5) * 2.0, a = smoothstep(1.0, 1.0 - clamp(1.5 * fwidth(at.y), 0.35, 0.6), d) * in.strength;
    if (a < 0.004) discard_fragment();
    half4 c = finish(in.ink, in.position, u); return half4(c.rgb * half(a), half(a));
}

VERT(wlSpeakersDust, Dot) {
    const uint each = 60; float own = hash1(float2(float(n), 3.0)), two = hash1(float2(float(n), 11.0)), three = hash1(float2(float(n), 23.0)), four = hash1(float2(float(n), 41.0)); float3 p; float size, much; SpkSound h = spkHear(s); SpkLamps l = spkLamps(u, stops, s, h); float3 ink;
    if (n < each * 6) {
        float4 e = s.hits[n / each % 3]; SpkDriver d = spkDrivers[n / each / 3]; float R = d.place.z, turn = fract(own + e.w * 5.3), angle = -(0.30 + 2.54 * turn), r = R * mix(0.32, 0.68, fract(two + e.w * 3.1)), age = e.x;
        float3 v = float3(0.7 * (three - 0.5), -(0.5 + 2.0 * four * four), 0.4 + 1.5 * fract(three * 7.0 + e.w)) * (0.5 + 0.8 * e.y); float drag = 4.5;
        p = float3(d.place.x + r * cos(angle), 0.02 + 0.27 * R * (0.70 * R - r) / (0.41 * R), d.place.y + r * sin(angle)) + v * (1.0 - exp(-age * drag)) / drag; p.z -= 0.10 * age + 0.20 * age * age; p.x += 0.02 * sin(age * 5.0 + own * 9.0) * age;
        much = age < 1.5 ? smoothstep(0.30, 0.70, e.y) * smoothstep(0.0, 0.05, age) * exp(-age * 2.4) * (0.35 + 0.65 * own) * (1.0 - s.state.y) : 0.0; size = 0.0022 + 0.0022 * two * two; ink = l.left * 0.8 + l.right * 0.8 + l.low * 1.0 + l.back * 0.3;
    } else {
        float go = u.flow * 0.010; p = float3(mix(-3.4, 2.0, fract(own + go * (0.4 + three))), 1.2 - 3.6 * two, mix(0.0, 2.7, fract(four - go * (0.3 + 0.8 * own)))) + 0.05 * float3(sin(u.flow * 0.5 + own * 40.0), 0.0, sin(u.flow * 0.37 + two * 40.0));
        much = 0.30 * smoothstep(0.2, 0.9, three) * (0.6 + 0.4 * sin(u.flow * (0.6 + own) + two * 20.0)); size = 0.0032 + 0.0050 * smoothstep(0.3, 1.0, two); ink = (l.left * smoothstep(0.6, -2.4, p.x) + l.right * smoothstep(0.0, 1.6, p.x) + l.back * 0.6) * 0.8;
    }
    Dot o; float4 at = spkSeen(p, u); o.position = float4(at.xy, 0.5, 1.0); o.size = max(1.5, size * spkCamX.x * 0.5 * tall(u) * 16.0 / 9.0 / (spkView(u).scale.y * at.w)); o.ink = ink * 1.9; o.strength = much; return o;
}

// MARK: - Balloon Night

// -------------------------------------------------------------- balloons
// Dusk over a misty valley, and hot-air balloons that light up as their burners are fired, and the mist, the grass and the trees round them.
// Each kind of sound fires one: the kick the large one, the snare the next, which lights the wood under it, the hats and four ranges of notes
// the small ones. (Their cloth showed the notes, panel by panel, for a day: "balloon visualising with the pattern was a bad idea sorry".)
/// The music as a level, of which the gaps between the notes are part (measured against two songs: of the voice the loudest few of its bands say
/// most, their mean very little, and a band held against its own last second less than the band itself). 0...1, and less in a quiet passage.
static float balLevel(S s, int from, int to, float hard, float low, float wide) { float v = 0.0, reach = 0.42 + 0.68 * s.info.z; for (int k = from; k < to; k++) v += pow(max(0.0, s.bands[k]), hard); v = pow(v / float(to - from), 1.0 / hard) / reach; return clamp((v - low) / wide, 0.0, 1.1) * mix(0.55, 1.0, smoothstep(0.05, 0.7, s.info.z)); }
static float balVoice(S s) { return balLevel(s, 21, 45, 12.0, 0.54, 0.32); }
/// One note's own: band `x` with its neighbours.
static float balNote(S s, float x) { int k = int(clamp(x, 0.0, 1.0) * 60.0); return balLevel(s, k, k + 4, 4.0, 0.36, 0.48); }
struct Aloft { float2 at; float size, kind, hue; };   // where it hangs (`aloftAt`), how high its cloth is, which of the three it is, how far round its colours begin
constant int aloftAll = 7;
constant Aloft alofts[aloftAll] = { { float2(0.610, 0.370), 0.040, 2, 2.6 }, { float2(0.820, 0.318), 0.064, 1, 1.4 }, { float2(0.360, 0.395), 0.050, 2, 0.6 }, { float2(0.190, 0.345), 0.086, 1, 3.2 }, { float2(0.975, 0.312), 0.112, 2, 4.1 }, { float2(-0.470, 0.063), 0.184, 1, 2.0 }, { float2(0.320, 0.115), 0.500, 0, 0.0 } };
/// How bright each one's flame is now.
/// (It is fired at once, and dies down over most of a second.)
static float aloftFired(S s, int from, float falls) { float most = 0.0; for (int k = from; k < from + 3; k++) if (s.hits[k].y > 0.0) most = max(most, s.hits[k].y * exp(-s.hits[k].x * falls)); return most; }
static float aloftFlame(int n, S s) {
    float t = s.info.w, idle = s.state.y * 0.55 * pow(0.5 + 0.5 * sin(t * (0.55 + 0.07 * float(n)) + float(n) * 2.4), 3.0);
    if (n == 6) return 0.06 + 1.25 * s.flash.y * exp(-s.flash.x * 3.4) + 0.16 * balVoice(s) + idle * 1.3;
    if (n == 5) return 0.06 + 1.30 * aloftFired(s, 8, 3.8) + idle;
    if (n == 0) return 0.07 + 1.20 * aloftFired(s, 16, 6.5) + idle;
    float note = balNote(s, n == 4 ? 0.60 : n == 3 ? 0.24 : n == 2 ? 0.40 : 0.52); return 0.07 + 1.25 * note * note + idle;
}
/// From the picture's own units (its height is 1, the large balloon at the right) to the screen's: a vertical one has the balloon in its middle, a very wide one comes nearer.
struct BalView { float2 mid; float near; };
static BalView balView(U u) { float shape = u.size.x / u.size.y; BalView v; v.near = max(1.0, shape / 2.30); v.mid = float2(0.25 * smoothstep(1.55, 0.70, shape), 0.042 * smoothstep(1.0, 1.5, v.near)); return v; }
/// Where it hangs. They go with the wind and not with the song (the owner, 27 Dec 2026: "balloons need to move a bit not to the music tho"):
/// the small ones cross the valley from one side to the other and come round again; the two whose light lies on the ground wander about their places.
/// (At first the large one went 4 points a second, and nobody saw it: "any reasons balloons arent moving around slowly?" It is about 25 now, on the large screen.)
/// No two of them ever touch. The small ones all go with one wind, each a little faster and slower in its turn, and so none overtakes another. (`at` is how far
/// round they begin, and how high they go.) They pass high over the one at the left, and sink behind the large one, which hides them whole: none looks out over its top.
static float2 aloftAt(int n, U u) {
    float f = float(n), t = u.time; float2 at = alofts[n].at;
    if (n < 5) {
        BalView w = balView(u); float half_ = clamp(0.5 * u.size.x / u.size.y / w.near + 0.16, 1.15, 1.31), x = (fract(at.x + t * 0.0158 / (2.0 * half_)) * 2.0 - 1.0) * half_ + 0.055 * sin(t * (0.061 + 0.009 * f) + f * 1.7);
        float high = 0.28 + (at.y - 0.28) / (w.near * w.near), low = 0.200 - 0.28 * alofts[n].size + 0.010 * sin(f * 2.0);
        return float2(x, mix(high, low, smoothstep(-0.20, 0.14, x) * smoothstep(0.98, 0.56, x)) + (0.024 - 0.10 * alofts[n].size) * sin(t * (0.150 + 0.021 * f) + f * 2.3));
    }
    if (n == 5) return at + float2(0.125 * sin(t * 0.127 + 1.1) + 0.018 * sin(t * 0.29), 0.028 * sin(t * 0.300 + 0.4) + 0.006 * sin(t * 0.43));
    return at + float2(0.165 * sin(t * 0.140) + 0.022 * sin(t * 0.31 + 1.0), 0.062 * sin(t * 0.205 + 2.0) + 0.010 * sin(t * 0.47));
}
constexpr sampler balSky(filter::linear, mip_filter::linear, address::clamp_to_edge);
static float2 balAt(float2 p) { return float2(0.5 + p.x / 2.37037, 0.5 - p.y); }
/// The light of a balloon, in the colours of its cloth: another one from each side of it.
/// (Mist is grey: it takes only some of the colour, and so the cloth stands out from it.)
static float3 balGlow(Stops stops, float hue, float side) { return quiet(mix(album(stops, hue + 1.0, 0.74), album(stops, hue + (side > 0.0 ? 3.0 : 0.0), 0.64), 0.55 * smoothstep(0.05, 0.80, abs(side))), 0.52); }
/// The light the two throw. In the picture is what the mist, the wood and the ground give back of it (rendered with each of them at three places of its way, and
/// the light itself taken out again); how strong it is at `p` goes by how near the balloon is now. So it lies round about the balloon wherever that has drifted, and the trees stay.
static float2 balLit(float2 back, float2 p, float2 big, float2 far) { float2 a = p - big, b = p - far; return back * back * float2(0.3658 * pow(0.0400 + dot(a, a), -0.90), 0.0562 * pow(0.0025 + dot(b, b), -0.55)); }
fragment half4 wlBalloonsBackground(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> valley [[texture(0)]]) {
    BalView w = balView(u); float2 p = at2(in.position, u) / w.near + w.mid; float3 v = valley.sample(balSky, balAt(p)).rgb; float t = u.flow;
    float2 big = aloftAt(6, u), far = aloftAt(5, u); v = float3(v.r * v.r, balLit(v.gb, p, big, far)); v.g *= 0.35 + 0.65 * sqrt(v.g);
    // The last of the light, low between the hills, and night above.
    float3 sky = mix(album(stops, 1.0, 0.74), album(stops, 2.0, 0.42), smoothstep(0.02, 0.36, p.y)); sky = mix(sky, album(stops, 3.0, 0.30), 0.75 * smoothstep(0.20, 0.55, p.y));
    float drift = 0.86 + 0.28 * noise1(float2(p.x * 1.6 - t * 0.050, p.y * 7.0 + 0.5 * p.x));
    float3 c = quiet(sky, 0.58) * v.r * 0.34 * drift;
    c += balGlow(stops, 0.0, p.x - big.x) * v.g * 0.52 * aloftFlame(6, s); c += balGlow(stops, 2.0, (p.x - far.x) * 1.5) * v.b * 0.50 * aloftFlame(5, s);
    return finish(c, in.position, u);
}
/// Each cloth is sewn of twenty-four strips of twenty-one panels, in a pattern of its own.
struct AloftOut { float4 position [[position]]; float2 uv; float2 q; float flame [[flat]]; int n [[flat]]; float4 air [[flat]]; };
vertex AloftOut wlBalloonVertex(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    Aloft a = alofts[n]; BalView w = balView(u); float t = u.time, f = float(n), shape = u.size.x / u.size.y; float2 k = float2(v == 1 || v == 2 || v == 4 ? 0.5 : -0.5, v == 2 || v == 4 || v == 5 ? 0.5 : -0.5);
    // (The picture is 1.336 high where the cloth is 1, and 0.8065 as wide as high; the middle of the cloth lies 0.155 above its own.)
    float2 q = k * float2(1.336 * 0.8065, 1.336); float2 d = q - float2(0.0, 0.135); if (n % 2 == 1) d.x = -d.x; d.x *= 1.0 + 0.006 * sin(t * 0.7 + f); d = turn2(d, 0.040 * sin(t * (0.27 + 0.03 * f) + f * 1.9) + 0.008 * sin(t * 0.90 + f)) * a.size * (1.0 + 0.012 * sin(t * 0.09 + f));
    float2 p = (aloftAt(int(n), u) + d - w.mid) * w.near; AloftOut o; o.position = float4(p * float2(2.0 / shape, 2.0), 0, 1); o.q = q; float2 at = float2(k.x + 0.5, 0.5 - k.y); o.uv = a.kind < 0.5 ? at * float2(1000.0 / 1500.0, 1.0) : float2(1000.0 / 1500.0 + at.x / 3.0, (at.y + (a.kind > 1.5 ? 1.0 : 0.0)) * 0.5); o.flame = aloftFlame(int(n), s); o.n = int(n);
    // (The small ones are a long way off: there is evening air before them, and so they do not look like a part of the large one when they go behind it.)
    float thick = 0.38 * smoothstep(0.18, 0.09, a.size); o.air = float4(quiet(mix(album(stops, 1.0, 0.70), album(stops, 2.0, 0.45), 0.5), 0.58) * 0.16 * thick, 1.0 - thick); return o;
}
/// Which strip (or row) a place on the cloth lies in, and how far across it: `rough` counts them, `fine` goes to and fro, 0 at every other seam and 1 at those between.
static float2 aloftCell(float rough, float fine) { float even = 2.0 * round((rough - fine) * 0.5), odd = 2.0 * round((rough - 2.0 + fine) * 0.5) + 1.0; return abs(even + fine - rough) < abs(odd + 1.0 - fine - rough) ? float2(even, fine) : float2(odd, 1.0 - fine); }
/// How much light a panel lets through, and which colour of the cover it has: broad upright stripes with a band round them; rings; a stair that winds round it.
static float2 aloftShows(int kind, int2 cell) {
    int strip = cell.x, row = clamp(cell.y, 0, 20);
    if (kind == 0) { int three = ((strip + 240) / 2) % 3; if (row == 12 || row == 13) return float2(1.0, 2.2); return three == 0 ? float2(0.96, 1.2) : three == 1 ? float2(0.60, 0.0) : float2(0.78, 0.6); }
    if (kind == 1) return row % 5 < 2 ? float2(0.95, 1.2) : float2(0.58, 0.0);
    int k = ((strip + row) % 6 + 6) % 6; return k < 2 ? float2(0.95, 1.6) : k < 4 ? float2(0.62, 0.0) : float2(0.78, 0.8);
}
fragment half4 wlBalloonFragment(AloftOut in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> light [[texture(1)]], texture2d<float> panels [[texture(2)]], texture2d<float> cover [[texture(3)]], texture2d<float> place [[texture(4)]]) {
    // The cloth stirs a little, most at its foot.
    float2 uv = in.uv; float low = smoothstep(0.35, -0.40, in.q.y), t = u.time; uv.x += 0.0011 * low * sin(in.q.y * 34.0 + t * 2.3 + in.q.x * 9.0) * step(-0.445, in.q.y);
    float a = cover.sample(balSky, uv).r; float3 v = light.sample(balSky, uv).rgb; a = max(a, smoothstep(0.55, 0.95, v.r) * step(in.q.y, -0.40)); if (a < 0.004) discard_fragment(); float hue = alofts[in.n].hue, sewn = smoothstep(-0.450, -0.440, in.q.y);
    // Which panel this is, and what it shows: its neighbour over the nearer seam as well, so that a seam is as fine as the picture allows.
    int kind = int(alofts[in.n].kind); float2 at = place.sample(balSky, uv).rg, own = panels.sample(balSky, uv).rg; float x = (0.30 + 0.70 * at.x) * 24.0, y = at.y * 21.0; float2 across = aloftCell(x, own.x), along = aloftCell(y, own.y);
    float2 thin = max(fwidth(own), 0.012) * 0.75, over = 0.5 * smoothstep(thin, float2(0.0), min(float2(across.y, along.y), 1.0 - float2(across.y, along.y))); int2 cell = int2(int(across.x), int(along.x)), next = int2(across.y > 0.5 ? 1 : -1, along.y > 0.5 ? 1 : -1);
    float2 here = aloftShows(kind, cell), side = aloftShows(kind, cell + int2(next.x, 0)), above = aloftShows(kind, cell + int2(0, next.y)); here = mix(mix(here, side, over.x), above, over.y); float shown = here.x, tone_ = here.y;
    float3 lit_ink = album(stops, hue + tone_, 0.76), dark_ink = album(stops, hue + tone_ + 0.3, 0.52); lit_ink = mix(lit_ink, vivid(lit_ink), 0.60); dark_ink = mix(dark_ink, vivid(dark_ink), 0.40);
    float3 ink = mix(dark_ink * 0.85, lit_ink, shown);
    // (It is lit from inside, and all but dark between two firings: that is what is seen of the music.)
    float g = in.flame, e = v.r * v.r * (0.13 + 1.00 * min(1.2, g)) * 1.1 + pow(v.g, 1.85) * (0.05 + 1.10 * g) * 1.35; e *= 1.55 * mix(0.60, 1.20, shown);
    float3 hot = mix(album(stops, hue + 1.0, 0.95), float3(1.0), 0.55); float3 lit_ = mix(ink, hot, 0.60 * smoothstep(1.0, 3.2, e)) * e; float3 dusk = album(stops, 1.0, 0.70) * (0.06 + 0.10 * smoothstep(0.3, -0.5, in.q.x)) * v.b * v.b;
    // Under the mouth: ropes, burner and basket, and the flame itself.
    float3 fire = mix(vivid(album(stops, hue + 1.0, 0.80)), hot, smoothstep(-0.535, -0.485, in.q.y)); float3 below = fire * (v.r * v.r * 0.35 + v.g * v.g * 1.7 * g) + dusk * 0.5; float3 c = mix(below, lit_ + ink * dusk * 1.6, sewn);
    float far = 1.0 - smoothstep(0.03, 0.40, alofts[in.n].size); c *= mix(1.0, 0.80, far);
    c = c * in.air.a + in.air.rgb; half4 o = finish(c, in.position, u); return half4(o.rgb * half(a), half(a));
}
/// Mist that goes by before it all, low down, in whatever light there is.
struct BalMistOut { float4 position [[position]]; };
vertex BalMistOut wlBalloonMist(uint v [[vertex_id]]) { float2 k = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 0.0 : -1.0); BalMistOut o; o.position = float4(k, 0, 1); return o; }
fragment half4 wlBalloonMistFragment(BalMistOut in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> valley [[texture(0)]]) {
    BalView w = balView(u); float2 p = at2(in.position, u) / w.near + w.mid; float t = u.flow, band = smoothstep(-0.02, -0.20, p.y) * smoothstep(-0.62, -0.36, p.y); if (band < 0.002) discard_fragment();
    float2 q = float2(p.x * 1.9 - t * 0.055, p.y * 6.5 + 0.35 * sin(p.x * 2.0 + t * 0.06)); float a = layers<4>(q + 0.9 * layers<2>(q * 0.7 + float2(t * 0.03, 5.0))), b = layers<3>(q * float2(0.6, 1.4) + float2(-t * 0.05, 11.0)); float thick = smoothstep(0.40, 0.78, a) * 0.60 + smoothstep(0.42, 0.75, b) * 0.35; thick *= band;
    float2 down = p + float2(0.0, 0.02), big = aloftAt(6, u), far = aloftAt(5, u); float3 v = valley.sample(balSky, balAt(down), level(5.0)).rgb; v.gb = balLit(v.gb, down, big, far);
    float3 c = album(stops, 2.0, 0.45) * 0.014 + balGlow(stops, 0.0, p.x - big.x) * v.g * 0.50 * aloftFlame(6, s) + balGlow(stops, 2.0, (p.x - far.x) * 1.5) * v.b * 0.56 * aloftFlame(5, s);
    half4 o = finish(c, in.position, u); return half4(o.rgb * half(thick), half(thick));
}

// MARK: - Valves

// ---------------------------------------------------------------- valves
// An old amplifier in a dark room, photographed once for every lamp in it: each of its eight valves, the lamp in its
// meters and three in the room. The valves stand as the notes do, the lowest on the left in the biggest, and each
// glows as loud as its own part of the music is now, so that they light each other, the chassis and what stands behind.
//<table
constant float4 vlvPlace[8] = { float4(0.3801, 0.5957, 0.2604, 0.0342), float4(0.4640, 0.5917, 0.2887, 0.0312), float4(0.5431, 0.5846, 0.3285, 0.0267), float4(0.6113, 0.5838, 0.3569, 0.0184), float4(0.6614, 0.5767, 0.3528, 0.0143), float4(0.7173, 0.5772, 0.4068, 0.0152), float4(0.7596, 0.5718, 0.4162, 0.0096), float4(0.8068, 0.5722, 0.4445, 0.0113) };   // each valve on the picture: across, foot, top; and its half width
constant float3 vlvTop[8] = { float3(-1.868, 0.835, 2.760), float3(-1.136, 0.808, 2.617), float3(-0.422, 0.881, 2.410), float3(0.161, 0.762, 2.270), float3(0.655, 0.899, 2.270), float3(1.133, 0.765, 2.005), float3(1.557, 0.863, 1.940), float3(1.960, 0.743, 1.800) };
constant float3x3 vlvCard[2] = { float3x3(float3(8.01666, -0.33580, -0.10797), float3(0.03827, -4.34762, -0.02906), float3(-5.56907, 3.31980, 1.0)), float3x3(float3(8.13541, -0.33580, -0.10798), float3(0.07024, -4.34761, -0.02906), float3(-6.66906, 3.31980, 1.0)) };   // from the picture to a meter's card
constant float4 vlvBox[2] = { float4(0.6354, 0.6375, 0.7467, 0.7835), float4(0.7591, 0.6292, 0.8678, 0.7729) };   // where each lies on the picture
constant float4 vlvCamX = float4(4.32418, -1.02996, -0.00984, 4.39540), vlvCamY = float4(0.22279, 0.86640, 7.85082, -13.03340), vlvCamW = float4(0.24715, 0.96113, -0.12305, 18.66254);
//table>
struct VlvInk { float4 position [[position]]; float4 low [[flat]]; float4 high [[flat]]; float4 heard [[flat]]; float4 needles [[flat]]; };
struct VlvView { float2 scale, mid; };
static VlvView vlvView(U u) {
    float wide = u.size.x / u.size.y, own = 16.0 / 9.0; VlvView v; v.scale = wide > own ? float2(1.0, own / wide) : float2(max(wide / own, 0.66), max(1.0, 0.66 * own / wide));
    v.mid = float2(clamp(0.59, 0.5 * v.scale.x, 1.0 - 0.5 * v.scale.x), v.scale.y > 1.0 ? 1.0 - 0.5 * v.scale.y : clamp(0.505, 0.5 * v.scale.y, 1.0 - 0.5 * v.scale.y)); return v;
}
/// The mean of some bands, and how hard the last hit of a kind still rings.
static float vlvMean(S s, int from, int to) { float v = 0.0; for (int k = from; k < to; k++) v += s.bands[k]; return v / float(to - from); }
static float vlvRing(S s, int first, float quick) { float v = 0.0; for (int k = first; k < first + 3; k++) { float4 e = s.hits[k]; if (e.x < 0.7) v = max(v, e.y * exp(-e.x * quick)); } return v * (1.0 - s.state.y); }
constant int vlvEdge[9] = { 2, 8, 14, 21, 28, 36, 45, 54, 64 };
/// How hot each valve is. (A heater never goes quite out between two notes.)
static float vlvHeat(int n, U u, S s) {
    float v = vlvMean(s, vlvEdge[n], vlvEdge[n + 1]), hit = n < 2 ? 1.9 * vlvRing(s, 0, 6.0) : n > 5 ? 0.55 * vlvRing(s, 16, 8.0) : 0.0, still = 0.36 + 0.34 * sin(u.flow * (1.15 + 0.08 * float(n)) + float(n) * 2.4);
    return mix(0.022 + (n < 2 ? 0.85 : 1.45) * pow(v, 2.8) + hit * (0.35 + 0.65 * v), still, s.state.y);
}
VERT(wlValvesVertex, VlvInk) {
    float2 corner = float2(float((v << 1) & 2), float(v & 2)); VlvInk o; o.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);
    for (int k = 0; k < 4; k++) { o.low[k] = vlvHeat(k, u, s); o.high[k] = vlvHeat(k + 4, u, s); }
    float voice = 0.55 * vlvMean(s, 20, 44) + 0.45 * s.vocal; o.heard = float4(vlvMean(s, 2, 12), voice, vlvMean(s, 50, 64), 0.0);
    float rest = s.state.y; o.needles = float4(mix(clamp(0.03 + 0.74 * vlvMean(s, 2, 24) + 0.30 * vlvRing(s, 0, 7.0), 0.0, 1.08), 0.30 + 0.16 * sin(u.flow * 0.9), rest), mix(clamp(0.03 + 0.95 * vlvMean(s, 24, 60), 0.0, 1.08), 0.34 + 0.16 * sin(u.flow * 0.8 + 1.7), rest), 0.0, 0.0); return o;
}
static float3 vlvGel(float3 c) { float g = dot(c, float3(0.2126, 0.7152, 0.0722)); return max(0.0, mix(float3(g), c, 1.40)); }
/// What a valve's light is: half of them glow as metal does, red and then amber as it gets hotter; the others in the cover's colours.
static float3 vlvInk(int n, float heat, Stops stops) {
    float3 warm = mix(float3(1.25, 0.24, 0.035), float3(1.55, 0.50, 0.105), smoothstep(0.05, 1.2, heat)); if (n == 0 || n == 2 || n == 5 || n == 7) return warm;
    return vlvGel(album(stops, n == 1 ? 0.0 : n == 3 ? 2.0 : n == 4 ? 4.0 : 3.0, 0.68)) * 1.55;
}
/// Very bright is white-hot on film, not a flat patch: pressed before it is coloured.
static float vlvPress(float v) { return v / (1.0 + v / 2.3); }
/// The same for what glows: its glow keeps its colour, and only the wire itself goes over into white.
static float3 vlvGlow(float3 ink, float v) { float hot = v / (v + 26.0); return ink * (v / (1.0 + v / 1.15)) + mix(ink, float3(1.5, 1.25, 1.0), 0.55) * 1.5 * hot * hot; }
fragment half4 wlValvesBackground(VlvInk in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> one [[texture(0)]],
                                  texture2d<float> two [[texture(1)]], texture2d<float> three [[texture(2)]], texture2d<float> room [[texture(3)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge); float2 q = in.position.xy / u.pixelScale / u.size; VlvView view = vlvView(u); float2 uv = (q - 0.5) * view.scale + view.mid; float f = u.flow;
    float3 a = one.sample(fine, uv).rgb, b = two.sample(fine, uv).rgb, c = three.sample(fine, uv).rgb, d = room.sample(fine, uv).rgb; if (uv.y < 0.04) d = mix(room.sample(fine, uv, level(6.0)).rgb, d, smoothstep(0.0, 0.04, uv.y)); a *= a * a; b *= b * b; c *= c * c; d *= d * d;
    float light[8] = { a.r * 56.0, a.g * 56.0, a.b * 64.0, b.r * 90.0, b.g * 90.0, b.b * 78.0, c.r * 64.0, c.g * 64.0 }; float3 o = 0.0;
    for (int n = 0; n < 8; n++) { float heat = n < 4 ? in.low[n] : in.high[n - 4]; o += vlvGlow(vlvInk(n, heat, stops), light[n] * heat); }
    // The meters: a lamp over each card, and a needle before it that stands as high as the music is loud.
    float shade = 1.0, face = c.b;
    for (int k = 0; k < 2; k++) { float4 box = vlvBox[k]; if (uv.x < box.x || uv.y < box.y || uv.x > box.z || uv.y > box.w) continue;
        float3 g = vlvCard[k] * float3(uv, 1.0); float2 at = g.xy / g.z - float2(0.0, -0.43); float turn = mix(-0.62, 0.517, in.needles[k]); float2 way = float2(sin(turn), cos(turn)); float along = dot(at, way), off = dot(at, float2(way.y, -way.x)), wide = 0.0042 + 0.0030 * (1.0 - along / 0.66);
        float2 fall = at - float2(0.022, -0.030); float under = dot(fall, float2(way.y, -way.x)); shade *= 1.0 - 0.34 * smoothstep(0.022, 0.004, abs(under)) * smoothstep(0.69, 0.63, dot(fall, way)) * step(0.0, along);
        shade *= 1.0 - 0.95 * smoothstep(wide + 0.0045, wide - 0.0010, abs(off)) * smoothstep(0.665, 0.655, along) * smoothstep(0.10, 0.16, at.y); }
    float loud = 0.5 * (in.needles.x + in.needles.y); o += vlvGel(mix(album(stops, 1.0, 0.82), float3(1.0, 0.86, 0.62), 0.25)) * vlvPress(face * 2.6 * (0.45 + 0.75 * loud)) * shade;
    // The room: a tall soft lamp at the left, and one behind that throws the voice on the wall.
    o += vlvGlow(vlvGel(album(stops, 2.0, 0.60)), d.r * 2.0 * 1.35 * (0.80 + 0.25 * s.pad)) * shade; o += float3(0.55) * smoothstep(0.45, 1.0, d.r);
    float2 e = float2(uv.x * 16.0 / 9.0, uv.y); float pool = 0.24 + 1.15 * exp(-dot((e - float2(0.62 + 0.42 * sin(f * 0.42), 0.30 + 0.12 * sin(f * 0.50 + 1.0))) * float2(1.0, 1.5), (e - float2(0.62 + 0.42 * sin(f * 0.42), 0.30 + 0.12 * sin(f * 0.50 + 1.0))) * float2(1.0, 1.5)) * 2.4);
    o += vlvGel(album(stops, 3.4, 0.56)) * d.b * pool * (0.10 + 0.62 * in.heard.y + s.state.y * (0.30 + 0.26 * sin(f * 0.95)));
    // The two big ones reach the wall behind them, and so does every kick.
    float2 near = (e - float2(0.74, 0.40)) * float2(1.0, 1.15); o += (vlvInk(0, in.low.x, stops) * in.low.x * 0.62 + vlvInk(1, in.low.y, stops) * in.low.y * 0.38) * d.b * 0.62 * exp(-dot(near, near) * 5.5);
    // The snare: the lamp above and behind glances over the glass from one end to the other.
    float glance = 0.07; for (int k = 8; k < 11; k++) { float4 h = s.hits[k]; if (h.x > 0.6 || h.y <= 0.0) continue; float way = fract(h.w * 9.1) < 0.5 ? -1.0 : 1.0; glance += h.y * 1.9 * exp(-pow((uv.x - 0.59 - way * (-0.24 + 1.0 * h.x)) / 0.16, 2.0)) * exp(-h.x * 5.0); }
    o += mix(album(stops, 1.0, 0.88), float3(1.0), 0.25) * vlvPress(d.g * 3.0 * 0.85 * glance);
    return finish(o * 1.15, in.position, u);
}
// Dust that rises in the warm air over the valves, lit by whichever it is over.
VERT(wlValvesDust, Dot) {
    float own = hash1(float2(float(n), 3.0)), two = hash1(float2(float(n), 11.0)), three = hash1(float2(float(n), 23.0)), four = hash1(float2(float(n), 41.0)); int k = int(n % 8); float3 p = vlvTop[k]; float up = fract(own + u.flow * (0.022 + 0.030 * two)), high = 2.6 * up;
    p += float3((three - 0.5) * (0.5 + 1.1 * up) + 0.10 * sin(u.flow * 0.6 + own * 40.0) + 0.06 * sin(high * 5.0 + two * 30.0), (four - 0.5) * 0.9, -0.35 + high);
    float4 at = float4(p, 1.0); float w = dot(vlvCamW, at); float2 uv = 0.5 + 0.5 * float2(dot(vlvCamX, at), -dot(vlvCamY, at)) / w; VlvView view = vlvView(u); uv = (uv - view.mid) / view.scale;
    float heat = vlvHeat(k, u, s); Dot o; o.position = float4(uv.x * 2.0, -uv.y * 2.0, 0.5, 1.0); o.size = tall(u) / view.scale.y * (0.0013 + 0.0016 * four * four); o.ink = vlvInk(k, heat, stops) * (0.25 + 1.2 * heat) * 0.9; o.strength = 0.55 * smoothstep(0.0, 0.12, up) * exp(-high * 1.3) * (0.4 + 0.6 * sin(u.flow * (0.9 + own) + two * 20.0) * sin(u.flow * (0.9 + own) + two * 20.0)); return o;
}

// MARK: - Lanterns

// -------------------------------------------------------------- lanterns
// Paper lanterns on a slow black river. Each kind was shot in Blender by candle-light (a low flame, a tall one), by the light
// of a neighbour from the left and from the right, by the sky, and once more from under the water line for its mirror image.
// Each is a card that bobs and rocks; its mirror image is looked up along the ray that the moving water sends on. The near one
// is the bass and the kick; the row up the river has heard the same a little later, one after another: a beat drifts away
// with them. Three at the left sing, the small ones at the right are the high notes.
constant int lanternCount = 38;
constant float4 lanternAt[38] = { float4(-0.484, 31.8, 0.963, 5), float4(2.29, 30.6, 1.02, 2), float4(2.8, 28.7, 1.12, 4), float4(3.88, 25.1, 1.06, 4), float4(4.22, 24.5, 0.822, 2), float4(5.01, 21.9, 0.985, 1), float4(3.59, 20.1, 1.03, 3), float4(3.3, 18.8, 0.836, 3), float4(2.75, 16.6, 0.902, 3), float4(2.31, 15.6, 1.05, 0), float4(1.63, 14.9, 0.83, 0), float4(6.01, 14.1, 0.707, 0), float4(0.909, 13.3, 0.973, 4), float4(1, 12.7, 0.936, 2), float4(3.64, 12.6, 0.803, 0), float4(0.156, 11, 0.878, 5), float4(4.7, 10.5, 0.709, 1), float4(-0.523, 10.3, 0.963, 3), float4(2.42, 9.08, 0.802, 5), float4(-0.662, 9.07, 0.871, 0), float4(-0.736, 8.45, 1.08, 4), float4(-1.49, 7.89, 1.1, 0), float4(3.44, 7.69, 0.679, 0), float4(-1.39, 6.93, 1.07, 5), float4(1.65, 6.59, 0.845, 5), float4(-1.27, 6.06, 0.921, 3), float4(2.54, 5.64, 0.65, 3), float4(1.31, 5.46, 0.789, 5), float4(-0.904, 5.14, 0.883, 4), float4(2.02, 4.96, 0.837, 5), float4(-1.42, 4.7, 0.95, 3), float4(-0.595, 4.59, 1.02, 1), float4(-0.239, 3.92, 1.01, 3), float4(1.82, 3.89, 0.79, 4), float4(-1.62, 3.75, 1, 0), float4(-0.259, 3.41, 1.02, 1), float4(-1.02, 2.95, 0.95, 2), float4(0.235, 1.5, 1, 6) };
constant float4 lanternPlays[38] = { float4(0, 5.28, 0.354, 9.51), float4(0, 5.06, 0.639, 9.14), float4(0, 4.84, 0.155, 8.77), float4(0, 4.62, 0.04, 8.4), float4(0, 4.4, 0.915, 8.03), float4(0, 4.18, 0.189, 7.66), float4(0, 3.96, 0.24, 7.29), float4(0, 3.74, 0.368, 6.92), float4(0, 3.52, 0.277, 6.55), float4(0, 3.3, 0.753, 6.18), float4(0, 3.08, 0.222, 5.81), float4(2, 0.942, 0.71, 9.4), float4(0, 2.86, 0.179, 5.44), float4(0, 2.64, 0.114, 5.07), float4(2, 0.904, 0.911, 8.8), float4(0, 2.42, 0.262, 4.7), float4(2, 0.866, 0.0171, 8.2), float4(0, 2.2, 0.541, 4.33), float4(2, 0.828, 0.557, 7.6), float4(0, 1.98, 0.401, 3.96), float4(0, 1.76, 0.164, 3.59), float4(0, 1.54, 0.661, 3.22), float4(2, 0.79, 0.418, 7), float4(0, 1.32, 0.509, 2.85), float4(2, 0.752, 0.57, 6.4), float4(0, 1.1, 0.798, 2.48), float4(2, 0.714, 0.42, 5.8), float4(2, 0.676, 0.255, 5.2), float4(0, 0.88, 0.819, 2.11), float4(2, 0.638, 0.64, 4.6), float4(1, 0.56, 0.5, 3.4), float4(0, 0.66, 0.978, 1.74), float4(0, 0.44, 0.691, 1.37), float4(2, 0.6, 0.291, 4), float4(1, 0.46, 0.7, 1.7), float4(0, 0.22, 0.382, 1), float4(1, 0.35, 0.3, 2.6), float4(0, 0, 0.1, 0) };
constant float3 lanternEye = float3(0.0, 0.0, 0.34); constant float lanternTilt = -0.060, lanternWide = 0.5;
constant float4 lanternRect = float4(0.44, 0.20, 0.42, 0.746667);      // the near one's part of the picture: left, top, width, height
constant float lanternUnder = 0.30;                                     // how much lower its mirror image was shot
struct LanternView { float2 mid; float scale; };
/// The part of the 16:9 picture a screen shows (`uv` = mid + place * scale; a place is in screen heights from the middle, down).
static LanternView lanternView(U u) {
    float wide = u.size.x / u.size.y; LanternView v; v.scale = min(1.0, (16.0 / 9.0) / wide) / snug(u, 0.72); v.mid = float2(mix(0.5, 0.625, smoothstep(1.5, 0.8, wide)), wide > 16.0 / 9.0 ? mix(0.635, 0.5, v.scale) : 0.5); return v;
}
static float3 lanternRay(float2 uv) { float2 q = (uv - 0.5) * 2.0 * lanternWide; float c = cos(lanternTilt), n = sin(lanternTilt), up = -q.y * (9.0 / 16.0); return float3(q.x, c - n * up, n + c * up); }
static float3 lanternSeen(float3 way) { float c = cos(lanternTilt), n = sin(lanternTilt), z = way.y * c + way.z * n, up = way.z * c - way.y * n; return float3(0.5 + way.x / (z * 2.0 * lanternWide), 0.5 - up / (z * 2.0 * lanternWide) * (16.0 / 9.0), z); }
/// A kick is one soft swell that comes from behind us and runs up the river: how high it stands at `y`, and how steep.
static float2 lanternSwell(S s, float2 at) {
    float2 sum = 0.0; for (int k = 0; k < 6; k++) { float4 e = s.hits[k]; if (e.x > 5.0 || e.y <= 0.0) continue; float p = (at.y + 0.16 * at.x + 0.7 - 1.9 * e.x) / 0.42, h = 0.017 * e.y * exp(-p * p) * exp(-e.x * 0.35); sum += float2(h, -2.0 * p / 0.42 * h); }
    return sum;
}
/// How the water leans at `at`, on a scale `soft` (a level of the picture): two sheets of ripples that cross.
static float2 lanternLean(texture2d<float> water, float2 at, float t, float soft) {
    constexpr sampler tile(filter::linear, mip_filter::linear, address::repeat);
    float2 a = water.sample(tile, at / 2.4 + float2(-0.021, 0.030) * t, level(soft)).rg - 0.502, b = water.sample(tile, float2(at.x * 0.8 + at.y * 0.6, at.y * 0.8 - at.x * 0.6) / 1.31 + float2(0.034, -0.017) * t, level(soft + 0.9)).rg - 0.502, c = water.sample(tile, at / 9.1 + float2(-0.004, 0.009) * t, level(max(0.0, soft - 1.9))).rg - 0.502;
    b = float2(b.x * 0.8 - b.y * 0.6, b.x * 0.6 + b.y * 0.8); return (a * 0.55 + b * 0.40 + c * 0.55) * 0.19;
}
/// How bright number `i` burns, 0 to about 1.2, and its colour.
static float lanternLoud(S s, int i) {
    float4 p = lanternPlays[i]; float v;
    if (p.x < 0.5) { v = crisp(max(heard(s, p.y, 0.05), max(heard(s, p.y, 0.11), heard(s, p.y, 0.17)))); }
    else if (p.x < 1.5) { float a = 0.0; for (int k = 0; k < 4; k++) a += bandAt(s, p.y - 0.03 + 0.03 * float(k)) / 4.0; v = min(1.0, 0.24 * s.vocal + 0.85 * a * (0.5 + 0.7 * a)); }
    else v = crisp(max(bandAt(s, p.y - 0.02), bandAt(s, p.y + 0.02)));
    return v;
}
static float lanternHit(S s) { float f = 0.0; for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 0.45) continue; f = max(f, e.y / max(0.3, smoothstep(0.0, 0.07, e.x)) * exp2(-e.x / 0.13) * (1.0 - smoothstep(0.28, 0.45, e.x))); } return f * (1.0 - s.state.y); }
static float3 lanternInk(Stops stops, float c) { float3 k = album(stops, c, 0.70); return k / max(0.3, max(k.x, max(k.y, k.z))); }
/// The two flames: (low, tall). It never goes out, it only burns down.
static float2 lanternBurns(S s, U u, int i) {
    float v = lanternLoud(s, i), q = lanternPlays[i].z; bool near = i == lanternCount - 1; if (near) v = 0.08 + v * 0.80 + 1.00 * lanternHit(s);
    float flick = 1.0 + 0.10 * (noise1(float2(u.time * 5.0, q * 90.0)) - 0.5) + 0.10 * (noise1(float2(u.time * 1.3, q * 70.0 + 9.0)) - 0.5); return float2(0.13 + 0.60 * v, (near ? 1.05 : 0.80) * v * v) * flick;
}

struct LanternAir { float4 position [[position]]; float3 near [[flat]], sings [[flat]], row [[flat]], fine [[flat]], sky [[flat]], dusk [[flat]]; };
vertex LanternAir wlLanternAir(uint v [[vertex_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    LanternAir o; o.position = float4(float2(float((v << 1) & 2), float(v & 2)) * 2.0 - 1.0, 0.0, 1.0); o.near = o.sings = o.row = o.fine = 0.0;
    for (int i = 0; i < lanternCount; i++) { float2 b = lanternBurns(s, u, i); float3 c = lanternInk(stops, lanternPlays[i].w) * (b.x + b.y); if (i == lanternCount - 1) o.near = c; else if (lanternPlays[i].x < 0.5) o.row += c / 24.0; else if (lanternPlays[i].x < 1.5) o.sings += c / 3.0; else o.fine += c / 10.0; }
    o.sky = album(stops, 3.0, 0.40); o.dusk = album(stops, 2.0, 0.50); return o;
}
constant float lanternShore = 42.0;                                     // how far off the bank is
/// The night over the river at `uv` in the picture: the sky, the mist that lies over the far bank, and before it the bank with its trees, dark. `trees`: how much of them.
static float3 lanternNight(float2 uv, LanternAir in, texture2d<float> bank, texture2d<float> mist, float t, float soft, float trees, thread float &there) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge), tile(filter::linear, mip_filter::linear, address::repeat);
    float up = 0.393 - uv.y; float cloud = mist.sample(tile, float2(uv.x * 0.9 + t * 0.0022, uv.y * 1.6), level(max(0.0, soft))).r;
    float3 c = in.sky * (0.0016 + 0.012 * exp(-max(0.0, up) * 8.0)) * (0.55 + 0.9 * cloud) + in.dusk * 0.016 * exp(-max(0.0, up) * 16.0) * exp(-pow((uv.x - 0.42) / 0.34, 2.0));
    // Mist lies along the bank and takes the light of what floats before it.
    float low = mist.sample(tile, float2(uv.x * 1.7 - t * 0.0060, uv.y * 5.0), level(max(0.0, soft))).g * 0.65 + mist.sample(tile, float2(uv.x * 4.1 + t * 0.0090, uv.y * 11.0 - t * 0.002), level(max(0.0, soft))).b * 0.35, h = up - 0.012;
    low = saturate(1.0 + 3.4 * (low - 0.50)) * exp(-pow(max(0.0, h) / 0.075, 1.4)); float3 glow = in.row * 0.060 * exp(-pow((uv.x - 0.54) / 0.27, 2.0)) + in.fine * 0.026 * smoothstep(0.4, 0.95, uv.x) + in.sings * 0.014 * exp(-uv.x * 3.0) + in.sky * 0.010; c += low * glow;
    // Only a little of it is on this side of the trees. The lanterns' light reaches them faintly, from below.
    float3 b = bank.sample(fine, float2(uv.x, uv.y / 0.5), level(max(0.0, soft + 0.35))).rgb; there = b.z * smoothstep(-0.12, 0.02, uv.y) * trees; b *= b;
    float3 tree = (in.row * exp(-pow((uv.x - 0.52) / 0.30, 2.0)) * 1.3 + in.fine * 0.5 * smoothstep(0.45, 0.9, uv.x) + in.sings * 0.12) * b.x * (0.004 + 0.010 * exp(-max(0.0, up) / 0.010)) + in.sky * (0.0006 + b.y * 0.0008) + low * glow * (0.10 + 0.16 * exp(-max(0.0, up) / 0.016));
    return mix(c, tree, there);
}
fragment half4 wlLanternRiver(LanternAir in [[stage_in]], U u [[buffer(0)]], S s [[buffer(3)]], array<texture2d<float>, 9> pic [[texture(0)]]) {
    LanternView v = lanternView(u); float2 p = at2(in.position, u), uv = v.mid + float2(p.x * 9.0 / 16.0, -p.y) * v.scale; float3 d = lanternRay(uv), c = 0.0, night = 0.0; float there = 0.0, none;
    // (The bank stands in the water a little below the line where water and sky would meet.)
    if (uv.y < 0.412) night = lanternNight(uv, in, pic[6], pic[8], u.time, log2(2400.0 * v.scale / (tall(u) * 16.0 / 9.0)), 1.0, there);
    if (uv.y < 0.3985) c = night;
    else {
        float far = min(60.0, -lanternEye.z / min(-1e-4, d.z)); float2 at = d.xy * far; float foot = far * 2.0 * lanternWide * v.scale / tall(u) * (16.0 / 9.0) * 0.6;
        float2 lean = lanternLean(pic[7], at, u.time, max(0.0, log2(foot / 2.4 * 512.0))) + float2(0.0, lanternSwell(s, at).y);
        float3 n = normalize(float3(-lean, 1.0)), e = normalize(d), r = reflect(e, n); r.z = abs(r.z) + 0.002; float go = max(0.5, lanternShore - at.y) / max(0.05, r.y); float3 to = lanternSeen(float3(at + r.xy * go, r.z * go) - float3(0.0, 0.0, lanternEye.z)); float shows = 0.05 + 0.95 * pow(1.0 - saturate(-dot(e, n)), 5.0);
        float away = smoothstep(4.0, 20.0, far);
        // (Far off a pixel covers many ripples: the trees' image is softer there and fainter.)
        c = lanternNight(float2(to.x, min(to.y, 0.405)), in, pic[6], pic[8], u.time, 2.0 + 3.0 * away, 1.0 - 0.7 * away, none) * min(1.0, shows * 1.15);
        float veil = 1.0 - exp(-max(0.0, far - 6.0) / 24.0); c = mix(c, lanternNight(float2(uv.x, 0.388), in, pic[6], pic[8], u.time, 1.0, 0.0, none) * 0.8, veil);
        // The water is not quite clear: it holds a little of the light that falls into it close by.
        float2 a = at - float2(0.235, 1.46); c += in.near * 0.0016 / (dot(a, a) + 0.060) * (0.8 + 3.0 * (lean.y + 0.02)); c = mix(c, night, there);
    }
    // A breath of mist round the near one.
    float2 m = (uv - float2(0.617, 0.52)) * float2(16.0 / 9.0, 1.0); c += in.near * 0.0045 * exp(-length(m) * 2.6);
    return finish(c * 1.6, in.position, u);
}

struct Lantern { float4 position [[position]]; float2 at; float3 ink [[flat]], left [[flat]], right [[flat]]; float2 burns [[flat]]; float4 place [[flat]]; float2 rocks [[flat]]; int kind [[flat]]; int mirror [[flat]]; };
vertex Lantern wlLanternVertex(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    int i = int(n) % lanternCount; Lantern o; o.mirror = int(n) < lanternCount ? 1 : 0; float4 L = lanternAt[i], P = lanternPlays[i]; o.kind = int(L.w); float t = u.time, q = P.z * 40.0;
    // They wander a little, bob, and are rocked by what runs through under them.
    float2 at = L.xy + (o.kind == 6 ? 0.35 : 1.0) * float2(0.07 * sin(t * 0.17 + q) + 0.03 * sin(t * 0.41 + q * 2.0), 0.05 * sin(t * 0.13 + q * 1.7)) * (0.6 + 0.10 * L.y); float2 swell = lanternSwell(s, at), aside = lanternSwell(s, at + float2(0.25, 0.0));
    o.rocks = float2(0.016 * sin(t * 0.83 + q) + 0.010 * sin(t * 1.37 + q * 1.3) + (aside.x - swell.x) * 5.0 + swell.y * 0.35, 0.0035 * sin(t * 1.05 + q * 0.7) + swell.x * 0.8); o.place = float4(at, L.z, L.y);
    o.ink = lanternInk(stops, P.w); o.burns = lanternBurns(s, u, i); o.left = o.right = 0.0;
    for (int k = 0; k < lanternCount; k++) { if (k == i) continue; float2 w = lanternAt[k].xy - L.xy, b = lanternBurns(s, u, k); float3 c = lanternInk(stops, lanternPlays[k].w) * (b.x + b.y) / (dot(w, w) + 0.10); float side = 0.5 + 0.5 * w.x / max(0.05, length(w)); o.right += c * side; o.left += c * (1.0 - side); }
    float2 corner = float2(v == 1 || v == 2 || v == 4 ? 1.0 : 0.0, v == 2 || v == 4 || v == 5 ? 1.0 : 0.0); float3 w;
    if (o.mirror == 1) { float r = o.kind == 6 ? 0.36 : 0.40; w = float3(at.x + mix(-r, r, corner.x) * L.z, at.y, mix(-1.05, 0.05, corner.y) * L.z); o.at = 0.0; }
    else {
        float2 l; if (o.kind == 6) { float2 uv = lanternRect.xy + float2(corner.x, 1.0 - corner.y) * lanternRect.zw; float3 d = lanternRay(uv); l = (lanternEye + d * (1.5 / d.y)).xz - float2(0.235, 0.0); o.at = float2(corner.x, 1.0 - corner.y); }
        else { l = float2(mix(-0.30, 0.30, corner.x), mix(-0.03, 0.57, corner.y)) * L.z; o.at = float2(corner.x, 1.0 - corner.y); }
        l = turn2(l, o.rocks.x); w = float3(at.x + l.x, at.y, l.y + o.rocks.y);
    }
    float3 z = lanternSeen(w - lanternEye); LanternView e = lanternView(u); float2 place = (z.xy - e.mid) / e.scale; o.position = float4(place.x * 2.0 * (16.0 / 9.0) * u.size.y / u.size.x * z.z, -place.y * 2.0 * z.z, 0.0, z.z); return o;
}
/// Its paper by the light of its own flame: the colour of the paper, and nearly white where the flame is close.
static float3 lanternPaper(float3 ink, float2 v, float2 burns) { float x = pow(v.x, 1.3) * burns.x * 1.45 + pow(v.y, 1.2) * burns.y * 1.35; return ink * pow(x, 1.25) * 1.05 + (ink * 0.45 + 0.55) * x * x * x * 0.40 / (1.0 + 0.25 * x * x); }
fragment half4 wlLanternFragment(Lantern in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], array<texture2d<float>, 9> pic [[texture(0)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_zero); bool near = in.kind == 6; float2 cell = float2(float(in.kind % 3), float(in.kind / 3)); float3 c; float there;
    if (in.mirror == 0) {
        float2 uv = near ? in.at : (cell + clamp(in.at, 0.004, 0.996)) / float2(3.0, 2.0); float3 a = near ? pic[0].sample(fine, uv).rgb : pic[3].sample(fine, uv).rgb, b = near ? pic[1].sample(fine, uv).rgb : pic[4].sample(fine, uv).rgb; there = smoothstep(0.02, 0.98, a.z); if (there < 0.004) discard_fragment();
        a *= a; b *= b; c = lanternPaper(in.ink, a.xy, in.burns) + (in.left * b.x + in.right * b.y) * (near ? 0.018 : 0.0085) + album(stops, 3.0, 0.45) * b.z * 0.010; c /= max(0.25, there);
    } else {
        LanternView v = lanternView(u); float2 p = at2(in.position, u), uv = v.mid + float2(p.x * 9.0 / 16.0, -p.y) * v.scale; float3 d = lanternRay(uv); if (d.z > -0.002) discard_fragment(); float far = -lanternEye.z / d.z, foot = far * 2.0 * lanternWide * v.scale / tall(u) * (16.0 / 9.0), deep = foot * far / lanternEye.z; c = 0.0; there = 0.0;
        // A pixel far off covers a long strip of water: several looks along it.
        float fineness = max(0.0, near ? 4.5 : 2.2 + log2(512.0 / (0.60 * in.place.z) * foot / (16.0 / 9.0) * in.place.y / far)); int looks = near ? 2 : 4; for (int k = 0; k < looks; k++) {
            float2 at = d.xy * far + float2(0.0, deep * ((float(k) + 0.5) / float(looks) - 0.5)); float2 lean = lanternLean(pic[7], at, u.time, max(0.0, log2(foot / 2.4 * 512.0) - 0.4)) + float2(0.0, lanternSwell(s, at).y);
            float3 e = normalize(float3(at, -lanternEye.z)), n = normalize(float3(-lean, 1.0)), r = reflect(e, n); if (r.y < 0.01 || r.z < 0.0) continue;
            float go = (in.place.y - at.y) / r.y; if (go < 0.0) continue; float2 l = float2(at.x + r.x * go - in.place.x, r.z * go - in.rocks.y); l = turn2(l, -in.rocks.x) / in.place.z; float3 a;
            if (near) { float3 w = lanternSeen(float3(0.235 + l.x, 1.5, -l.y) - lanternEye); float2 q = (w.xy - lanternRect.xy - float2(0.0, lanternUnder)) / lanternRect.zw; a = pic[2].sample(fine, float2(q.x, 1.0 - q.y), level(fineness)).rgb; if (l.y < 0.0) a = 0.0; }
            else { float2 q = float2((l.x + 0.30) / 0.60, (0.57 - l.y) / 0.60); if (any(q != saturate(q))) continue; a = pic[5].sample(fine, (cell + clamp(q, 0.004, 0.996)) / float2(3.0, 2.0), level(fineness)).rgb; }
            float shows = 0.05 + 0.95 * pow(1.0 - saturate(-dot(e, n)), 5.0); there += a.z; a *= a; c += lanternPaper(in.ink, a.xy, in.burns) * min(0.80, 0.10 + shows * 0.95);
        }
        c /= float(looks); there /= float(looks); if (there < 0.004) discard_fragment(); c /= max(0.25, there);
    }
    half4 f = finish(c * 1.6, in.position, u); return half4(f.rgb * half(there), half(there));
}

// MARK: - Wet Crossing (27 Dec 2026)

// ================================================== Wet Crossing, second version
// The same photograph and pictures, a little closer (1.15 times), and heard anew: every light is as loud as its sound all the time and
// falls back at once, so that the streaks on the wet road are meters one can read. Red light is the bass, green light the voice,
// headlamps the kick; the street lamps and their streaks are the notes in order, low ones at the left. Rain is fine, seen before a
// lamp, and gusts with a snare. (`crossLight`, `crossApart`, `crossSignal` and the rest are the first version's.)

/// How loud the notes at `x` are against their own last second.
static float cross2Fresh(S s, float x) { float now = bandAt(s, x), low = now, high = now; for (int k = 1; k < 9; k++) { float v = rowAt(s, 3 * k, x); low = min(low, v); high = max(high, v); } return pow(clamp((now - low) / max(0.10, high - low), 0.0, 1.1), 1.6); }
static float cross2Note(S s, float x) { return 0.14 + 0.55 * crisp(bandAt(s, x)) + 1.05 * cross2Fresh(s, x); }
/// Where a lamp and its streak stand: which notes are its own, in hundredths of the spectrum.
constant uchar cross2Place[32] = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 16, 27, 20, 32, 40, 44, 47, 51, 60, 55, 68, 72, 78, 0, 0, 0, 23, 0, 0 };
vertex CrossLit wlWetCrossing2Vertex(uint v [[vertex_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    CrossLit o; o.position = float4(v == 1 ? 3.0 : -1.0, v == 2 ? 3.0 : -1.0, 0.0, 1.0);
    uint2 e[32]; e[0] = uint2(0); float still = s.state.y;
    // Red light is the bass and the kick, wherever it is, green light the voice, and headlamps are the kick alone.
    float red = 0.10 + 0.35 * lowNow(s) + 0.70 * s.kick + 0.28 * (cross2Fresh(s, 0.07) + cross2Fresh(s, 0.13)), green = 0.10 + 1.15 * sungNow(s) * sungNow(s) + 0.24 * (cross2Fresh(s, 0.40) + cross2Fresh(s, 0.50) + cross2Fresh(s, 0.60)), head = 0.10;
    for (int k = 0; k < 3; k++) { float4 h = s.hits[k]; if (h.x < 1.0) head += 2.3 * h.y * exp(-h.x * 6.5); }
    for (int id = 1; id < 32; id++) {
        float own = fract(float(id) * 0.7548777), slow = 0.82 + 0.46 * sin(u.time * (0.35 + 0.40 * own) + own * 40.0);
        if (id < 9) { bool ours = id == 3 || id == 4 || id == 7 || id == 8; float r_ = mix(red, slow, still), g_ = mix(green, slow, still); e[id] = crossPack(crossSignal(id, u, 1.0) * float4(ours ? g_ : r_, 0.5 * (r_ + g_), ours ? r_ : g_, 1.0)); continue; }
        float level = id == 9 ? red : id == 10 || id == 12 ? green : id == 27 || id == 28 ? 0.60 + 0.45 * head : id == 26 ? 0.10 + 0.55 * green : id == 30 ? 0.20 + 0.40 * green : id == 11 ? green : id == 31 ? 0.62 + 0.22 * s.info.z : cross2Note(s, float(cross2Place[id]) / 100.0);
        level = mix(level, id == 31 ? 0.95 : slow, still);
        if (id == 9 || id == 10 || id == 12) { e[id] = crossPack(float4(level, 0.0, 0.0, 0.0)); continue; }
        float3 tone = id == 15 ? float3(1.0, 0.62, 0.30) : id == 26 ? float3(0.90, 0.97, 1.0) : id == 28 ? float3(0.86, 0.95, 1.0) : id == 27 ? float3(1.0, 0.90, 0.76) : float3(1.0, 0.80, 0.62);
        if (crossDyed(id)) { float3 dye = album(stops, id == 13 ? 0.0 : id == 29 ? 2.0 : id == 16 ? 4.0 : id == 11 ? 1.0 : float(id) * 0.77 + 0.3, 0.66); dye *= 1.12 / max(max(dye.x, max(dye.y, dye.z)), 0.05); tone = mix(tone, dye, id == 26 ? 0.55 : 0.92); }
        // A breath of the cover in what the headlamps throw over the wet stone at the left, the largest light there is.
        else if (id == 27 || id == 28) { float3 dye = album(stops, id == 27 ? 0.0 : 0.5, 0.70); dye *= 1.05 / max(max(dye.x, max(dye.y, dye.z)), 0.05); tone = mix(tone, dye, 0.30); }
        // (What headlamps throw on the road goes up and down further than they do.)
        e[id] = crossPack(float4(tone * level, id == 27 || id == 28 ? mix((0.14 + 1.0 * head) / (0.60 + 0.45 * head), 1.0, still) : id == 31 ? 1.0 : mix(1.0, level, 0.60)));
    }
    #define PAIR(k) uint4(e[k], e[(k) + 1])
    o.a0 = PAIR(0); o.a1 = PAIR(2); o.a2 = PAIR(4); o.a3 = PAIR(6); o.a4 = PAIR(8); o.a5 = PAIR(10); o.a6 = PAIR(12); o.a7 = PAIR(14); o.a8 = PAIR(16); o.a9 = PAIR(18); o.b0 = PAIR(20); o.b1 = PAIR(22); o.b2 = PAIR(24); o.b3 = PAIR(26); o.b4 = PAIR(28); o.b5 = PAIR(30);
    #undef PAIR
    uint2 car[8];
    for (int i = 0; i < 8; i++) {
        float f = float(i), h = hash1(float2(f, 3.0)), k = hash1(float2(f, 9.0));
        if (i < 5) {
            // Towards us, on the road behind the tram stop, from there out to the left.
            float gone = fract(f * 0.2 + 0.17 * h + s.road.x * 0.0056), x = 1880.0 - 1960.0 * pow(gone, 1.2);
            float y = x > 1620.0 ? mix(2192.0, 2184.0, (x - 1620.0) / 250.0) : x > 1340.0 ? mix(2211.0, 2192.0, (x - 1340.0) / 280.0) : x > 760.0 ? mix(2224.0, 2211.0, (x - 760.0) / 580.0) : x > 380.0 ? mix(2262.0, 2224.0, (x - 380.0) / 380.0) : mix(2312.0, 2262.0, x / 380.0);
            float2 at = crossFull(x, y + 14.0 * (fract(k * 7.3) - 0.6)); float light = mix(0.30 + 0.9 * head, 0.75, still) * mix(0.6, 1.25, h) * mix(1.0, 0.65, gone) * smoothstep(0.0, 0.02, gone);
            car[i] = uint2(pack_float_to_unorm2x16(float2(at.x * 0.5 + 0.25, at.y)), pack_float_to_unorm2x16(float2(mix(8.0, 15.0, gone) * mix(0.68, 1.35, k) / 4592.0 * 50.0, light * 0.25)));
        } else {
            // Away from us, out from behind the far stop and up the road until the haze has them.
            const float3 way[7] = { float3(935, 440, 142), float3(858, 404, 134), float3(806, 338, 112), float3(787, 288, 86), float3(777, 252, 60), float3(770, 228, 38), float3(766, 214, 20) };
            float gone = fract((f - 5.0) / 3.0 + 0.10 * h + s.road.y * 0.0030), on = gone * 6.0; int n = min(5, int(on)); float3 at = mix(way[n], way[n + 1], on - float(n)); float2 c = crossFull(2700.0 + at.x / 1.5, 1750.0 + at.y / 1.5);
            float light = mix(0.55 + 0.75 * s.snare, 0.70, still) * smoothstep(1.0, 0.80, gone);
            car[i] = uint2(pack_float_to_unorm2x16(float2(c.x * 0.5 + 0.25, c.y)), pack_float_to_unorm2x16(float2(at.z / 1.5 * mix(0.90, 1.08, k) / 4592.0 * 10.0, light * 0.25)));
        }
    }
    o.c0 = uint4(car[0], car[1]); o.c1 = uint4(car[2], car[3]); o.c2 = uint4(car[4], car[5]); o.c3 = uint4(car[6], car[7]);
    return o;
}
#define LAMP(id) crossOpen((id) & 1 ? t[(id) >> 1].zw : t[(id) >> 1].xy)
static float3 cross2Together(CrossPart p, float3 map, thread const uint4 *t, float wet, float2 on) {
    int both = int(map.x * 255.0 + 0.5), r = both >> 4, g = both & 15, w = int(map.y * 255.0 + 0.5) & 31; float4 a = LAMP(r), b = LAMP(g), d = LAMP(w), haze = LAMP(31); float3 c = 0.0;
    // (The road goes up and down further than the lamps: they are too bright to look at, and it is not.)
    a.xyz *= mix(1.0, a.x + a.y + a.z, 0.70 * wet); b.xyz *= g == 11 ? 1.0 : mix(1.0, b.x + b.y + b.z, 0.70 * wet); if (w < 9) d.xyz *= mix(1.0, d.x + d.y + d.z, 0.70 * wet);
    c += p.red * mix(0.9, a.x, on.x); c += wet * most(p.red) * (crossAmber * a.y + crossGreen * a.z);
    if (g == 11) c += most(p.green) * b.xyz; else { c += p.green * mix(0.9, b.x, on.y); c += wet * most(p.green) * 1.3 * (crossAmber * b.y + crossRed * b.z); }
    // (A signal that is out leaves the night air about it as it is round about, not a black disc.)
    if (wet < 0.5) { c += p.red * 0.9 * min(1.0, 0.016 / (most(p.red) + 1e-5)) * on.x * saturate(1.0 - a.x); if (g != 11) c += p.green * 0.9 * min(1.0, 0.022 / (most(p.green) + 1e-5)) * on.y * saturate(1.0 - b.x); }
    float3 white; if (w < 9) { bool ours = w == 3 || w == 4 || w > 6; white = float3(1.0, 0.95, 0.90) * mix(sqrt(d.x), d.x, wet) + wet * (mix(crossWarm, crossAmber, 0.25) * d.y + mix(crossWarm, ours ? crossRed : crossGreen, 0.18) * d.z); } else white = d.xyz * mix(1.0, d.w, wet);
    return c + p.white * mix(haze.xyz, white, map.z);
}
static float cross2Rain(float2 p, float k, float t, float much) {
    float across = mix(120.0, 34.0, k), up = mix(17.0, 2.6, k), slant = 0.20 + 0.04 * sin(t * 0.21) + 0.05 * k; float2 q = float2((p.x + p.y * slant) * across, p.y * up);
    float col = floor(q.x), h = hash1(float2(col, 7.0 + k * 31.0)), fall = q.y + t * mix(7.6, 5.4, k) * (0.82 + 0.36 * h) + h * 37.0, cell = floor(fall); float2 r = hash2(float2(col + 13.0 * k, cell));
    float x = (fract(q.x) - 0.5 - 0.7 * (r.x - 0.5)) / mix(0.10, 0.065, k), y = fract(fall), length_ = mix(0.15, 0.36, r.y);
    return exp(-x * x) * smoothstep(0.0, 0.10, y) * smoothstep(length_, length_ * 0.6, y) * smoothstep(1.02 - much, 1.20 - much, r.x * 0.5 + 0.5 * h + 0.2 * r.y) * mix(0.4, 1.0, r.y);
}
fragment half4 wlWetCrossing2Background(CrossLit in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> photo [[texture(0)]], texture2d<float> lamps [[texture(1)]], texture2d<float> cars [[texture(2)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge), near(filter::nearest, address::clamp_to_edge);
    const uint4 t[16] = { in.a0, in.a1, in.a2, in.a3, in.a4, in.a5, in.a6, in.a7, in.a8, in.a9, in.b0, in.b1, in.b2, in.b3, in.b4, in.b5 };
    float2 p = at2(in.position, u); float wide = u.size.x / u.size.y, fit = max(wide / (16.0 / 9.0), 1.0), now = u.time; float2 uv = float2(p.x * (9.0 / 16.0), -p.y) * 0.87 / fit + float2(0.545 + 0.16 * smoothstep(1.7, 0.9, wide), mix(0.555, 0.60, smoothstep(1.0, 1.5, fit)));   // (a little closer, towards the tram stop at the right; a narrow screen has the stop itself)
    float3 seen = photo.sample(fine, uv).rgb, c; float road = smoothstep(0.652, 0.690, uv.y); float3 map = lamps.sample(near, uv).rgb; float grain = 1.0, run = 0.0;
    if (uv.y > 0.652) {
        // The water on the road: what it mirrors sways, further the nearer it is, and the fuller the music, the more the wind stirs it.
        // (Bands ran down it to you, one for every bass note, and pushed whole rows of it aside at once.)
        float deep = max(0.0, uv.y - 0.600), Y = 0.11 / deep; float2 on = float2((uv.x - 0.64) * Y * 3.0, Y);
        float dot_ = 0.87 / (fit * tall(u)), wind = waterWind(s); Water w = water<4>(float2(2.67 * (uv.x - 0.64), 1.80) / deep * 2.2, float2(1.50, 1.80 / deep) / deep * dot_ * 2.2, 1.48 * now, 0.0016 + 0.0030 * wind, 0.0016 + 0.0085 * wind);
        float2 stir = float2(noise1(float2(on.x * 2.2 + 3.0, Y * 30.0 + now * 1.3)) - 0.5, noise1(float2(on.x * 3.1 + 40.0, Y * 24.0 + now * 1.1)) - 0.5) + 0.5 * float2(noise1(float2(on.x * 7.0, Y * 80.0 + now * 2.6)) - 0.5, 0.0);
        float2 off = (stir * 0.050 + clamp(float2(2.0 * deep, 2.4) * w.lean, -0.06, 0.06)) * road * min(1.0, deep * 3.4);
        float3 here = pow(photo.sample(fine, uv, level(3.6)).rgb, float3(2.2)), there = pow(photo.sample(fine, uv + off, level(3.6)).rgb, float3(2.2));
        // The stones stay where they are: only the light on them moves.
        float3 light = crossLight(seen) * clamp(mix(float3((dot(there, float3(0.333)) + 0.006) / (dot(here, float3(0.333)) + 0.006)), (there + 0.006) / (here + 0.006), 0.62), 0.15, 2.8);
        grain = clamp(dot(seen, float3(0.333)) / max(0.03, pow(dot(here, float3(0.333)), 0.4545)), 0.0, 2.2);
        CrossPart part = crossApart(light); int both = int(map.x * 255.0 + 0.5); float2 lit_ = mix(crossNear(both >> 4, both & 15, uv), 1.0, smoothstep(0.0, 0.35, road)); float loose = (hash1(floor(uv * float2(900.0, 700.0))) - 0.5) * 0.012; c = 0.0;
        for (int k = 0; k < 5; k++) { float2 to = uv + off + float2((float(k) - 2.0) * 0.011 + loose, 0.0); to.y = max(to.y, uv.y > 0.668 ? 0.668 : uv.y); c += cross2Together(part, lamps.sample(near, to).rgb, t, smoothstep(0.0, 0.35, road), lit_) / 5.0; }
        // It glitters as the water runs over it, and a hat is drops landing here and there.
        run = noise1(float2(on.x * 5.0 + 9.0, Y * 60.0 - now * 1.7)) * noise1(float2(on.x * 2.0 - now * 0.25, Y * 14.0 + now * 0.7)); c *= mix(1.0, 0.46 + 2.75 * run, road);
        float own = hash1(floor(float2(on.x * 46.0, Y * 230.0))); c *= 1.0 + 6.0 * road * glint(s, own, 0.40) * smoothstep(0.90, 1.30, grain);
        // With no song a car passes behind you now and then, and its lamps sweep over the road.
        float sweep = fract(now / 11.0) * 1.8 - 0.4; c += s.state.y * pow(grain, 3.0) * float3(1.0, 0.86, 0.66) * road * 0.038 * (0.35 + 2.4 * run) * exp(-pow((uv.x - sweep - (uv.y - 0.66) * 0.35) / 0.15, 2.0)) * smoothstep(0.665, 0.74, uv.y);
    } else {
        int both = int(map.x * 255.0 + 0.5), ids[2] = { both >> 4, both & 15 };
        CrossPart part = crossApart(crossLight(seen));
        // The glow about a signal is mostly the camera's: a third as wide.
        for (int k = 0; k < 2; k++) if (ids[k] < 9) { float far_ = crossFrom(ids[k], uv) / crossSigns[ids[k]].z, less = mix(0.30, 1.0, exp(-max(0.0, far_ - 1.0) * 0.9)); if (k == 0) part.red *= less; else part.green *= less; }
        c = cross2Together(part, map, t, 0.0, crossNear(ids[0], ids[1], uv));
        // A signal that has changed shows another lens, above or below: its own is dark, and the light is that of the one over the
        // road, as the photograph has it (up to its left, where nothing is before it), in the lens's colour.
        for (int k = 0; k < 2; k++) { int id = ids[k]; if (id > 8) continue; float4 e = LAMP(id); if (e.w < 0.1 && e.x > 0.3) continue; float gone = 1.0 - min(1.0, e.x * 2.0);
            float from_ = crossFrom(id, uv) / crossSigns[id].z; float3 night = k == 1 ? float3(0.0016, 0.0190, 0.0165) : float3(0.0145, 0.0016, 0.0012);   // (the glass is dark, the air about it is not)
            c = mix(c, night * mix(0.30, 1.0, smoothstep(0.55, 1.25, from_)), gone * smoothstep(2.6, 1.5, from_)); }
        for (int k = 0; k < 2; k++) { int id = ids[k]; if (id > 8) continue; float4 e = LAMP(id), sign = crossSigns[id]; if (e.w < 0.1) continue; float d = crossLens(id) * e.w; float2 off = (uv - sign.xy - float2(d * 0.02, d)) * float2(1.0, 0.5625) * (crossSigns[4].z / sign.z); float far_ = length(off); if (far_ > 0.078) continue;
            float turn = 3.75 + 0.35 * sin(2.0 * atan2(off.y, off.x) + float(id)); CrossPart q = crossApart(crossLight(photo.sample(fine, crossSigns[4].xy + far_ * float2(cos(turn), sin(turn) / 0.5625), level(1.0)).rgb)); q.white = q.white * q.white / (q.white + 0.5); bool ours = k == 1; float3 lens = crossAmber * e.y + (ours ? crossRed : crossGreen * 1.15) * e.z;
            c += (most(q.green) * 1.35 * lens + 1.9 * q.white * sqrt(e.y + e.z) * mix(float3(1.0, 0.84, 0.66), lens / max(0.05, e.y + e.z), 0.12)) * smoothstep(0.078, 0.050, far_); }
        // Sheets of rain drift through the light.
        c *= mix(1.0, 0.72 + 0.56 * layers<2>(float2(uv.x * 7.0 + now * 0.22, uv.y * 4.0 - now * 0.30)) * 1.33, smoothstep(0.652, 0.60, uv.y));
    }
    // Cars: headlamps on their way out to the left, behind whatever stands there, and tail lamps going up the road.
    float before = (int(map.y * 255.0 + 0.5) & 32) != 0 ? 0.0 : 1.0; const uint4 traffic[4] = { in.c0, in.c1, in.c2, in.c3 };
    if (uv.y > 0.52) for (int i = 0; i < 8; i++) {
        uint2 e = i & 1 ? traffic[i >> 1].zw : traffic[i >> 1].xy; float2 at = unpack_unorm2x16_to_float(e.x), more = unpack_unorm2x16_to_float(e.y); at.x = at.x * 2.0 - 0.5; float light = more.y * 4.0, f = float(i), h = hash1(float2(f, 21.0)); float2 d = float2(uv.x - at.x, (uv.y - at.y) * 0.5625);
        if (i < 5) {
            float r = more.x / 50.0; if (abs(d.x) < r * 9.0 && abs(d.y) < r * 7.0 && uv.y < 0.70) {
                float2 q = d / r; float own = hash1(float2(f, 33.0)), one = length(q * float2(1.0, mix(0.85, 1.05, h))), two = length((q - float2(mix(2.0, 3.6, h), mix(-0.30, 0.05, own))) * float2(1.0, mix(1.1, 0.9, own))) * mix(1.0, 1.35, own), disc = exp(-pow(one, 2.6)) + mix(1.0, 0.45, own) * exp(-pow(two, 2.6)), air = 0.085 / (1.0 + 0.55 * one * one) + 0.06 / (1.0 + 0.55 * two * two);
                c += mix(float3(1.0, 0.74, 0.44), float3(0.72, 0.90, 1.0), smoothstep(0.2, 0.7, own)) * light * (disc * 9.0 + air * 2.2 * smoothstep(8.0, 2.0, one)) * before; }
            // Under it on the wet road.
            float x = d.x - 0.068 * d.y - r; if (road > 0.0 && abs(x) < 0.05) c += float3(0.95, 0.90, 0.78) * light * road * before * 0.50 * pow(grain, 3.0) * run * run * 4.0 * exp(-pow(x / (0.007 + 0.03 * (uv.y - 0.652)), 2.0)) * exp(-(uv.y - 0.652) * 7.0) * smoothstep(0.40, 0.34, at.x);
        } else {
            float r = more.x / 10.0 / 0.78; float2 q = d / float2(r, r * 0.8125) + 0.5; if (q.x > 0.0 && q.y > 0.0 && q.x < 1.0 && q.y < 1.0 && uv.y < 0.70) {
                float a = cars.sample(fine, float2(q.x * 0.5 + 0.5, q.y), level(0.0)).r * before; if (i == 6) q.x = 1.0 - q.x; float3 body = crossLight(cars.sample(fine, float2(q.x * 0.5, q.y), level(0.0)).rgb);
                // One is white, one dark, and one has no lamp up in its window.
                body *= mix(1.0, i == 5 ? 0.9 : i == 6 ? 0.10 : 0.34, smoothstep(0.40, 0.54, q.y)); if (i == 7) body = mix(body, float3(0.55, 0.13, 0.03), smoothstep(0.19, 0.10, length(q - float2(0.51, 0.25)))); c = mix(c, body * mix(float3(1.0, 0.55, 0.45), float3(0.8, 0.8, 0.85), h) * light, a * smoothstep(0.0, 0.25, light)); }
            float x = d.x - 0.068 * d.y; if (road > 0.0 && abs(x) < 0.05) c += crossRed * light * road * 0.16 * pow(grain, 3.0) * run * run * 4.0 * exp(-pow(x / (0.007 + 0.03 * (uv.y - 0.652)), 2.0)) * exp(-(uv.y - 0.652) * 5.0);
        }
    }
    // Rain, only where a lamp lights it, heavier with a snare.
    float3 air = crossSeen(photo.sample(fine, uv, level(6.0)).rgb); if (most(air) > 0.02) {
        air = cross2Together(crossApart(pow(air, float3(2.2))), float3(map.xy, max(map.z, 0.35)), t, 1.0, float2(1.0)); float much = 0.34 + 0.48 * s.snare, rain = 0.0;
        rain += 1.1 * cross2Rain(p, 0.0, now, much) + 1.0 * cross2Rain(p + 3.1, 0.4, now, much) + 0.45 * (1.0 - road) * cross2Rain(p + 7.7, 1.0, now, much * 0.9);
        c += min(air, 0.45) * smoothstep(0.015, 0.10, most(air)) * rain * (1.2 + 2.8 * s.snare) * mix(1.0, 0.16, road);
    }
    return finish(c, in.position, u);
}
#undef LAMP

// MARK: - Tape

// ------------------------------------------------------------------ tape
// A studio tape machine in a dark room, photographed once for every lamp in it. The reels were photographed whole and
// without their fronts; the openings are cut here and turn, while the light on the brushed metal stays where the lamps
// are. The left reel's lamp is the bass, the right one's the voice, the needles are the loudness, and the tape takes what
// has just been played away from the heads as light, up and on to the right-hand reel.
//<table
constant float3x3 tapPlane = float3x3(float3(10.37287, -0.90344, -0.18438), float3(0.02885, -5.43618, -0.03021), float3(-6.25738, 5.39691, 1.0));   // from the picture to the plane of the reels
constant float2 tapReel[2] = { float2(-1.3650, 3.4300), float2(1.3650, 3.4300) };
constant float tapPack[2] = { 1.040, 0.800 }, tapPath = 3.315;
constant float2 tapLean[4] = { float2(-1.275, 0.696), float2(1.450, 0.595), float2(0.917, 4.147), float2(-0.900, 0.362) };   // how a lamp slants on to the reels: left, right, snare, soft
constant float3x3 tapCard[2] = { float3x3(float3(10.28132, -0.76332, -0.18438), float3(-0.02553, -5.53788, -0.03021), float3(-4.58215, 4.64861, 1.0)), float3x3(float3(10.51362, -0.76332, -0.18437), float3(0.01253, -5.53788, -0.03021), float3(-5.84214, 4.64861, 1.0)) };
constant float3x3 tapPane[2] = { float3x3(float3(19.47528, -2.21574, -0.18438), float3(-0.04711, -16.02693, -0.03020), float3(-8.71706, 13.48931, 1.0)), float3x3(float3(19.91642, -2.21572, -0.18438), float3(0.02518, -16.02685, -0.03021), float3(-11.11016, 13.48924, 1.0)) };   // to what is seen through a meter's glass, -1 to 1
constant float4 tapCamX = float4(3.62488, -1.40901, -0.00467, 3.58030), tapCamY = float4(0.29986, 0.74871, 6.86637, -16.39175), tapCamW = float4(0.36926, 0.92197, -0.11666, 21.81797);
//table>
struct TapView { float2 scale, mid; };
static TapView tapView(U u) {
    float wide = u.size.x / u.size.y, own = 16.0 / 9.0; TapView v; v.scale = wide > own ? float2(1.0, own / wide) : float2(max(wide / own, 0.56), max(1.0, 0.56 * own / wide));
    v.mid = float2(clamp(0.575, 0.5 * v.scale.x, 1.0 - 0.5 * v.scale.x), v.scale.y > 1.0 ? 1.0 - 0.5 * v.scale.y : clamp(mix(0.360, 0.500, smoothstep(0.50, 0.75, v.scale.y)), 0.5 * v.scale.y, 1.0 - 0.5 * v.scale.y)); return v;
}
/// How fast the tape runs, and with it the reels: the fuller one slower.
constant float tapSpeed = 1.10;
static float tapMean(S s, int from, int to) { float v = 0.0; for (int k = from; k < to; k++) v += s.bands[k]; return v / float(to - from); }
static float tapRing(S s, int first, float quick) { float v = 0.0; for (int k = first; k < first + 3; k++) { float4 e = s.hits[k]; if (e.x < 0.7) v = max(v, e.y * exp(-e.x * quick)); } return v * (1.0 - s.state.y); }
static float3 tapGel(float3 c, float much) { float g = dot(c, float3(0.2126, 0.7152, 0.0722)); return max(0.0, mix(float3(g), c, much)); }
/// Where a lamp's light is very bright, it is pressed, and goes over into white.
static float3 tapLit(float3 ink, float v) { float hot = v / (v + 3.0); return ink * (v / (1.0 + v / 2.2)) + float3(0.9) * hot * hot * min(1.0, 3.0 * max(ink.r, max(ink.g, ink.b))); }
/// A black and white cover has no colour to give its lamps: they are two whites then, one as warm as a bulb and one as cool as a window.
static float3 tapWhites(float3 c, float cool, Stops stops) {
    float much = 0.0; for (int k = 0; k < 5; k++) much += 0.2 * length(stops[k].yz); float g = dot(c, float3(0.2126, 0.7152, 0.0722)); return mix(c, g * mix(float3(1.42, 0.92, 0.50), float3(0.62, 1.00, 1.55), cool), smoothstep(0.030, 0.010, much));
}
struct TapInk { float4 position [[position]]; float3 left [[flat]]; float3 right [[flat]]; float3 heads [[flat]]; float3 soft [[flat]]; float3 wall [[flat]]; float3 low [[flat]]; float3 mid [[flat]]; float3 high [[flat]]; float3 band [[flat]]; float4 more [[flat]]; };
VERT(wlTapeVertex, TapInk) {
    float2 corner = float2(float((v << 1) & 2), float(v & 2)); TapInk o; o.position = float4(corner * 2.0 - 1.0, 0.0, 1.0); float rest = s.state.y, f = u.flow;
    float bass = tapMean(s, 2, 12), voice = 0.55 * tapMean(s, 20, 44) + 0.45 * sungNow(s), highs = tapMean(s, 50, 64), loud = tapMean(s, 2, 60), kick = tapRing(s, 0, 6.0);
    o.low = tapWhites(tapGel(album(stops, 0.0, 0.68), 1.35), 1.0, stops); o.mid = tapWhites(tapGel(album(stops, 2.0, 0.68), 1.35), 0.0, stops); o.high = tapGel(album(stops, 1.0, 0.84), 1.15);
    o.left = o.low * mix(0.05 + 1.35 * pow(bass, 1.8) + 1.5 * kick, 0.62 + 0.50 * sin(f * 0.85), rest); o.right = o.mid * mix(0.06 + 1.75 * pow(voice, 1.7), 0.62 + 0.50 * sin(f * 0.75 + 2.4), rest);
    o.heads = mix(o.high, float3(1.0, 0.82, 0.60), 0.4) * mix(0.16 + 1.5 * highs * highs + 0.9 * tapRing(s, 16, 8.0), 0.45 + 0.25 * sin(f * 0.8 + 1.0), rest); o.soft = tapGel(album(stops, 3.0, 0.62), 1.2) * 0.30 + float3(0.035);
    o.wall = tapWhites(tapGel(album(stops, 3.4, 0.56), 1.4), 0.85, stops) * mix(0.05 + 0.80 * voice, 0.44, rest);
    float3 sum = 0.0; for (int k = 0; k < 6; k++) { float ago = 0.15 + 0.45 * float(k); float3 h = float3(heard(s, ago, 0.10), heard(s, ago, 0.50), heard(s, ago, 0.86)); h *= h; sum += (o.low * h.x + o.mid * h.y + o.high * h.z * 0.7) / 6.0; } o.band = sum;
    o.more = float4(mix(clamp(0.03 + 0.74 * tapMean(s, 2, 24) + 0.30 * tapRing(s, 0, 7.0), 0.0, 1.08), 0.30 + 0.16 * sin(f * 0.9), rest), mix(clamp(0.03 + 0.95 * tapMean(s, 24, 60), 0.0, 1.08), 0.34 + 0.16 * sin(f * 0.8 + 1.7), rest), loud, s.hat); return o;
}
/// The three openings of a reel, in its own turning measure: above 0 inside one.
static float tapOpen(float2 q) {
    float r = length(q), a = atan2(q.y, q.x), third = 2.0943951; a = abs(a - third * round(a / third)); float3 d = float3(r - 0.575, 1.155 - r, r * sin(1.0471976 - a) - 0.180);
    const float k = 0.085; float m = min(d.x, min(d.y, d.z)); return m - k * log(exp(-(d.x - m) / k) + exp(-(d.y - m) / k) + exp(-(d.z - m) / k)) + 0.012;
}
fragment half4 wlTapeBackground(TapInk in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> whole [[texture(0)]],
                                texture2d<float> open [[texture(1)]], texture2d<float> room [[texture(2)]], texture2d<float> little [[texture(3)]], texture2d<float> strip [[texture(4)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge); float2 q = in.position.xy / u.pixelScale / u.size; TapView view = tapView(u); float2 uv = (q - 0.5) * view.scale + view.mid; float f = u.flow;
    float3 a = whole.sample(fine, uv).rgb, c = room.sample(fine, uv).rgb, d = little.sample(fine, uv).rgb; if (uv.y < 0.04) c = mix(room.sample(fine, uv, level(6.0)).rgb, c, smoothstep(0.0, 0.04, uv.y)); a *= a * a; c *= c * c; d *= d * d;
    float3 g = tapPlane * float3(uv, 1.0), edge = 0.0, t = strip.sample(fine, uv).rgb; float2 at = g.xy / g.z; float brown = t.y; float px = length(fwidth(at)) * 0.75 + 0.0045;
    for (int k = 0; k < 2; k++) {
        float2 p = at - tapReel[k]; float r = length(p); if (r > 1.30 || r < 0.37) continue; float turn = u.time * tapSpeed / tapPack[k] + 1.3 * float(k), sn = sin(turn), cs = cos(turn); float2 own = float2(p.x * cs + p.y * sn, p.y * cs - p.x * sn); float w = tapOpen(own), hole = smoothstep(-px, px, w);
        // Fine scratches and the unevenness of thin metal go round with it.
        float mark = noise1(float2(atan2(own.y, own.x) * 9.0 + 40.0, r * 16.0)) - 0.5; a *= 1.0 + 0.16 * mark + 0.10 * sin(atan2(p.y, p.x) - turn);
        // Six small screws round the middle hold its two sides together.
        if (r < 0.52) { float six = atan2(own.y, own.x); six -= 1.0471976 * round(six / 1.0471976); float2 head = float2(r * cos(six) - 0.455, r * sin(six)); float far = length(head); a *= 1.0 - 0.80 * smoothstep(0.032 + px, 0.032, far) * smoothstep(0.018 - px, 0.018 + px, far) - 0.55 * smoothstep(0.010 + px, 0.010, far); }
        if (w > -0.05) {
            float3 b = open.sample(fine, uv).rgb; b *= b * b; float deep = mix(0.034, 0.27, smoothstep(tapPack[k] - 0.01, tapPack[k] + 0.09, r));
            // The front throws its shadow on what lies behind it, each lamp its own.
            for (int l = 0; l < 3; l++) { float2 from = p + tapLean[l] * deep; float2 turned = float2(from.x * cs + from.y * sn, from.y * cs - from.x * sn); float soft = 0.012 + 0.10 * deep; b[l] *= max(smoothstep(-soft, soft, tapOpen(turned)), smoothstep(1.32 - soft, 1.32 + soft, length(from))); }
            // (Tape shows in the opening: wound up, or on its way.)
            brown = max(brown, hole * t.z);
            a = mix(a, b, hole); c.g *= mix(1.0, 0.30, hole);
            // The cut edge catches whichever lamp it faces.
            float2 slope = float2(tapOpen(own + float2(0.01, 0.0)) - w, tapOpen(own + float2(0.0, 0.01)) - w); slope = normalize(slope + 1e-6); slope = float2(slope.x * cs - slope.y * sn, slope.x * sn + slope.y * cs); float rim = smoothstep(-0.026, -0.008, w) * (1.0 - hole);
            edge += rim * (in.left * (k == 0 ? 0.30 : 0.05) * pow(saturate(dot(slope, normalize(tapLean[0]))), 2.0) + in.right * (k == 1 ? 0.34 : 0.04) * pow(saturate(dot(slope, normalize(tapLean[1]))), 2.0) + in.soft * 0.5 * saturate(slope.y)); a *= 1.0 - 0.35 * rim;
        }
    }
    // The needles. (Glass keeps most of the room's light off the cards.)
    float shade = 1.0, glassed = 1.0;
    for (int k = 0; k < 2; k++) { float3 y = tapPane[k] * float3(uv, 1.0); float2 pane = abs(y.xy / y.z), far = (1.0 - pane) / max(fwidth(pane), 1e-5); float seen = saturate(min(far.x, far.y) + 0.5); if (seen <= 0.0 || y.z <= 0.0) continue; glassed = mix(1.0, 0.30, seen); float dark = 1.0;
        float3 z = tapCard[k] * float3(uv, 1.0); float2 n = z.xy / z.z - float2(0.0, -0.45); float turn = mix(-0.66, 0.55, in.more[k]); float2 way = float2(sin(turn), cos(turn)); float along = dot(n, way), off = dot(n, float2(way.y, -way.x)), wide = 0.0046 + 0.0032 * (1.0 - along / 0.70);
        float2 fall = n - float2(0.024, -0.030); float under = dot(fall, float2(way.y, -way.x)); dark *= 1.0 - 0.34 * smoothstep(0.024, 0.004, abs(under)) * smoothstep(0.73, 0.67, dot(fall, way)); dark *= 1.0 - 0.95 * smoothstep(wide + 0.0055, wide - 0.0010, abs(off)) * smoothstep(0.705, 0.695, along) * smoothstep(0.10, 0.16, n.y); shade *= mix(1.0, dark, seen); }
    float2 e = float2(uv.x * 16.0 / 9.0, uv.y), drift = (e - float2(0.55 + 0.42 * sin(f * 0.42), 0.34 + 0.15 * sin(f * 0.50 + 1.0))) * float2(1.0, 1.4); float pool = 0.20 + 1.20 * exp(-dot(drift, drift) * 2.4);
    float lit = shade * glassed; float3 o = tapLit(in.left, a.r * 0.8 * 9.5) * lit + tapLit(in.right, a.g * 2.0 * 2.8) * lit + tapLit(in.heads, c.r * 5.5) * lit + tapLit(in.soft, c.g * 1.2 * 3.4) * lit + in.wall * c.b * pool * 1.05 + edge;
    // The bass lamp goes past the reel and lies on the wall, too.
    float2 past = (e - float2(0.60, 0.46)) * float2(1.0, 1.1); o += in.left * c.b * 0.52 * exp(-dot(past, past) * 8.0);
    // The snare: a glance from above, from one reel to the other.
    for (int k = 8; k < 11; k++) { float4 h = s.hits[k]; if (h.x > 0.6 || h.y <= 0.0) continue; float way = fract(h.w * 9.1) < 0.5 ? -1.0 : 1.0; o += tapLit(mix(album(stops, 1.0, 0.88), float3(1.0), 0.3), a.b * 0.8 * 5.0) * h.y * 1.1 * exp(-pow((at.x - way * (-1.9 + 7.5 * h.x)) / 1.05, 2.0)) * exp(-h.x * 5.0) * lit; }
    // The meters' own lamps, and the key that is pressed.
    o += tapLit(tapGel(mix(album(stops, 1.0, 0.82), float3(1.0, 0.86, 0.62), 0.30), 1.3), d.r * 0.6 * 4.6 * (0.42 + 0.62 * in.more.z)) * shade; o += tapLit(in.high, d.g * 3.0 * (0.35 + 1.1 * in.more.w)) * 0.8;
    // The lamp over the right-hand side: the last three seconds.
    o += tapLit(in.band, d.b * 0.22) * lit;
    // The tape is brown and dull. What has just been played goes away along it as a change in its sheen.
    if (brown > 0.01) { float gone = min(1.0, t.x / max(t.z, 0.02)), ago = gone * tapPath / tapSpeed, sheen = 1.0; if (gone > 0.008 && gone < 0.995) { float3 h = smoothstep(float3(0.38, 0.35, 0.35), float3(0.95, 1.0, 1.0), float3(heard(s, ago, 0.10), heard(s, ago, 0.50), heard(s, ago, 0.86))); sheen = mix(0.65 + 1.15 * dot(h, float3(0.50, 0.35, 0.15)), 1.0, smoothstep(0.80, 0.99, gone)); }
        o = mix(o, mix(o, float3(dot(o, float3(0.2126, 0.7152, 0.0722))), 0.85) * float3(1.42, 0.88, 0.64) * 0.33 * sheen, brown); }
    return finish(o * 1.12, in.position, u);
}
// A little dust in the light of the two lamps.
VERT(wlTapeDust, Dot) {
    float own = hash1(float2(float(n), 3.0)), two = hash1(float2(float(n), 11.0)), three = hash1(float2(float(n), 23.0)), four = hash1(float2(float(n), 41.0)), go = u.flow * 0.012; float3 p = float3(mix(-4.6, 4.2, fract(own + go * (0.5 + three))), -1.0 - 3.0 * two, mix(0.6, 5.6, fract(four - go * (0.4 + own)))) + 0.12 * float3(sin(u.flow * 0.5 + own * 40.0), 0.0, sin(u.flow * 0.37 + two * 40.0));
    float4 at = float4(p, 1.0); float w = dot(tapCamW, at); float2 uv = 0.5 + 0.5 * float2(dot(tapCamX, at), -dot(tapCamY, at)) / w; TapView view = tapView(u); uv = (uv - view.mid) / view.scale;
    float bass = tapMean(s, 2, 12), voice = tapMean(s, 20, 44); Dot o; o.position = float4(uv.x * 2.0, -uv.y * 2.0, 0.5, 1.0); o.size = tall(u) / view.scale.y * (0.0012 + 0.0022 * four * four); o.ink = album(stops, 0.0, 0.70) * smoothstep(1.5, -3.5, p.x) * (0.25 + bass) + album(stops, 2.0, 0.70) * smoothstep(-1.5, 3.0, p.x) * (0.25 + voice);
    o.strength = 0.30 * smoothstep(0.2, 0.9, three) * (0.55 + 0.45 * sin(u.flow * (0.7 + own) + two * 20.0)); return o;
}

// MARK: - Ferro (27 Dec 2026)

// ================================================== Ferro, second version
// Magnetic liquid with a spike for each part of the sound, standing in a pool of itself and mirrored in it. Bright metal, in a room
// of the album's colours (as black oil it was a dark burr between two notes, 27 Dec 2026), lit by two lamps: a large soft one over its
// left shoulder and a narrow one behind it at the right. Low notes raise the
// spikes at the left, high ones those at the right; the bass swells all of it.
struct Bead2 { float4 position [[position]]; float3 at, normal; float deep, tip; float under [[flat]], own [[flat]]; float4 lamps [[flat]]; };
constant float pool2 = -0.40;                    // how high the pool lies
struct Levels2 { float a[17]; };
static float ferro2Fresh(S s, float x) { float now = bandAt(s, x), low = now, high = now; for (int k = 0; k < 5; k++) { float v = heard(s, 0.16 + 0.19 * float(k), x); low = min(low, v); high = max(high, v); } return pow(clamp((now - low) / max(0.10, high - low), 0.0, 1.1), 1.6) * (0.30 + 0.70 * smoothstep(0.05, 0.45, high)); }
/// Seventeen places of the spectrum, each against its own last second. (With no song slow waves go round it.)
static Levels2 ferro2Levels(S s) {
    Levels2 o; for (int n = 0; n < 17; n++) { float x = 0.05 + 0.80 * float(n) / 16.0, wave = 0.5 + 0.5 * sin(s.info.w * 0.85 - float(n) * 0.75 + 1.3 * sin(s.info.w * 0.31)); o.a[n] = mix(0.10 * bandAt(s, x) + 0.90 * ferro2Fresh(s, x), 0.10 + 0.72 * wave * wave, s.state.y); }
    return o;
}
/// How strong the large lamp is (the bass and the kick), the narrow one (the voice), and how far each lies on the pool round the foot.
static float4 ferro2Lamps(U u, S s) {
    float low = ferro2Fresh(s, 0.07) + ferro2Fresh(s, 0.13), sung_ = ferro2Fresh(s, 0.40) + ferro2Fresh(s, 0.52), still = s.state.y;
    return float4(mix(3.2 + 4.6 * s.kick + 1.6 * low, 5.0, still), mix(2.60 + 5.2 * sungNow(s) * sungNow(s) + sung_, 4.6, still), mix(0.10 + 0.55 * s.kick + 0.45 * low, 0.55 + 0.35 * sin(u.time * 0.6), still), mix(0.10 + 0.85 * sungNow(s) * sungNow(s) + 0.40 * sung_, 0.55 + 0.35 * sin(u.time * 0.47 + 2.0), still));
}
static Cam ferro2Cam(U u, S s) { float near = snug(u, 1.15); return alive(look(float3(-0.42 * near, 1.02, 4.5), float3(-0.42 * near, -0.02, 0.0), 2.55 * near, u), u, s, 0.45); }
static float3 bead2At(float3 d, S s, float t, thread const Levels2 &all, thread float &tip, thread float &who) {
    // How far the spikes round here lift it, one running into the next.
    float h = 0.0, y = clamp((1.0 - d.y) * 0.5 * spikes - 0.5, 0.0, spikes - 1.0); tip = 0.0; who = 0.0; float best = 0.0; int from = max(0, int(y) - 15), to = min(int(spikes) - 1, int(y) + 16);
    for (int k = from; k <= to; k++) {
        float3 own = fibonacci(uint(k), spikes); own.xz = turn2(own.xz, t); float gone = 1.0 - acos(min(1.0, dot(d, own))) / 0.31, dry = smoothstep(-0.50, -0.02, own.y); if (gone <= 0.0 || dry <= 0.0) continue;   // (none comes out of the pool itself)
        float at = clamp(0.5 + 0.56 * own.x, 0.0, 0.999) * 16.0; int n = int(at); float loud = mix(all.a[n], all.a[n + 1], at - float(n)) * (0.72 + 0.45 * hash1(float2(float(k), 3.0)));
        loud = (0.17 + 0.92 * loud * (1.0 + 0.25 * s.kick)) * dry; h += loud * (0.52 * pow(gone, 3.4) + 0.07 * gone * gone * (3.0 - 2.0 * gone)); tip = max(tip, gone * smoothstep(0.1, 0.5, loud)); if (gone > best) { best = gone; who = float(k); }
    }
    float3 p = d * (0.62 + 0.17 * (0.25 * all.a[0] + 0.5 * all.a[1] + 0.25 * all.a[2]) + 0.07 * s.kick + h); p.y = p.y * (1.0 - 0.06 * s.kick) - 0.06;
    // Its skin draws the pool up round its foot.
    float foot = max(0.0, p.y - pool2); p.xz *= 1.0 + 0.24 * exp(-foot * 6.5); return p;
}
static Bead2 bead2Skin(uint v, uint n, float across, float down, bool under, U u, S s) {
    float2 g = float2(float(v / 2), float(n + (v & 1))); float a = g.x / across * 6.2831853, b = 0.02 + g.y / down * 2.30, t = u.time * 0.030 + u.flow * 0.05;
    float3 d = float3(cos(a) * sin(b), cos(b), sin(a) * sin(b)); Levels2 all = ferro2Levels(s); float tip, other, who, whose; float3 p = bead2At(d, s, t, all, tip, who), side = normalize(cross(d, abs(d.y) < 0.95 ? float3(0, 1, 0) : float3(1, 0, 0))), up = cross(side, d); const float e = 0.014;
    float3 nrm = normalize(cross(bead2At(normalize(d + side * e), s, t, all, other, whose) - p, bead2At(normalize(d + up * e), s, t, all, other, whose) - p)); if (dot(nrm, d) < 0.0) nrm = -nrm;
    Cam c = ferro2Cam(u, s); Bead2 o; float3 q = p; if (under) { q.y = 2.0 * pool2 - p.y; float far_ = p.y - pool2; q.x += 0.030 * far_ * sin(p.y * 17.0 - u.time * 1.9) + 0.018 * far_ * sin(p.y * 31.0 + u.time * 2.7); }
    o.position = seen(c, q); o.at = p; o.normal = nrm; o.deep = p.y - pool2; o.tip = tip; o.under = under ? 1.0 : 0.0; o.own = hash1(float2(who, 9.0)); o.lamps = ferro2Lamps(u, s); return o;
}
VERT(wlFerro2Vertex, Bead2) { return bead2Skin(v, n, 280.0, 140.0, false, u, s); }
/// And as the pool shows it: coarser, for it is never still there.
VERT(wlFerro2Under, Bead2) { return bead2Skin(v, n, 210.0, 100.0, true, u, s); }
/// Drops a snare shakes off it, that fall back into the pool.
vertex Bead2 wlFerro2Drops(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]]) {
    uint k = n / 12, strip = n % 12; float4 e = s.hits[8 + k % 3]; float2 h = hash2(float2(float(k) + 3.0, floor(e.w * 97.0))); float t = e.x, a0 = h.x * 6.2831853, size = e.y * (0.020 + 0.036 * fract(h.y * 9.0)) * smoothstep(0.0, 0.05, t);
    float3 way = float3(cos(a0) * (0.5 + 0.5 * h.y), 0.0, sin(a0) * (0.5 + 0.5 * h.y)); float3 at = way * (0.72 + 0.95 * t) + float3(0.0, 0.22 + (1.5 + 1.1 * fract(h.x * 7.0)) * t - 3.4 * t * t, 0.0);
    float a = float(v / 2) / 20.0 * 6.2831853, b = float(strip + (v & 1)) / 12.0 * 3.14159265; float3 d = float3(cos(a) * sin(b), cos(b), sin(a) * sin(b)), p = at + d * size * float3(1.0, 1.0 + 0.6 * exp(-t * 6.0), 1.0);
    Bead2 o; o.position = seen(ferro2Cam(u, s), p); o.at = p; o.normal = d; o.deep = p.y - pool2; o.tip = 0.0; o.under = 0.0; o.own = 0.0; o.lamps = ferro2Lamps(u, s); if (size < 0.002 || t > 1.4 || at.y < pool2 - 0.05) o.position = float4(0, 0, 2, 1); return o;
}
/// The room, dark but for its two lamps. `r`: the way one looks; `pool`: 1 in the pool, where the narrow lamp is seen only as its glow.
static float3 studio2(float3 r, float sway, float pool, float4 lamps, Stops stops, S s) {
    // (The large one is carried slowly to and fro.)
    float3 z1 = normalize(float3(-0.72, 0.92, 0.30)); z1.xz = turn2(z1.xz, 0.60 * sin(sway)); float3 x1 = normalize(cross(float3(0, 1, 0), z1)), y1 = cross(z1, x1), z2 = normalize(float3(0.86, 0.34, -0.62)); z2.xz = turn2(z2.xz, 0.30 * sin(sway * 1.3 + 2.0)); float3 x2 = normalize(cross(float3(0, 1, 0), z2)), y2 = cross(z2, x2);
    // The large one is brightest in its middle, as cloth before a lamp is; the narrow one is a tube.
    float d1 = dot(r, z1), d2 = dot(r, z2); float3 c = album(stops, 3.0, 0.30) * (0.035 + 0.030 * r.y);
    { float2 way = float2(cos(sway * 0.45), sin(sway * 0.45)); float along = dot(r.xz, way), across_ = dot(r.xz, float2(-way.y, way.x)), high = smoothstep(-0.10, 0.75, r.y); c += mix(album(stops, 2.5 + 2.1 * along, 0.66), album(stops, 2.5 + 2.1 * across_, 0.50), high) * 1.35 * (0.35 + 0.65 * high) * (0.55 + 0.45 * sin(3.4 * along - 2.6 * across_ + r.y * 2.0)) * mix(1.0, 0.25, pool); }
    if (d1 > 0.05) { float2 q = float2(dot(r, x1), dot(r, y1)) / d1; float in_ = smoothstep(0.74, 0.58, abs(q.x)) * smoothstep(0.56, 0.42, abs(q.y)); c += mix(album(stops, 0.0, 0.74), float3(1.0, 0.97, 0.93), 0.14) * in_ * (0.40 + 0.95 * exp(-dot(q, q) * 2.6)) * lamps.x; c += album(stops, 0.0, 0.52) * 0.60 * exp(-dot(q, q) * 0.9); }
    if (d2 > 0.05) { float2 q = float2(dot(r, x2), dot(r, y2)) / d2; c += mix(album(stops, 4.0, 0.76), float3(1.0), 0.10) * smoothstep(0.15, 0.09, abs(q.x)) * smoothstep(1.25, 0.95, abs(q.y)) * lamps.y * (1.0 - pool); c += album(stops, 4.0, 0.58) * (0.10 + 0.115 * lamps.y) * exp(-q.x * q.x * 1.3 - q.y * q.y * 0.5); }
    return c;
}
/// What the liquid shows of it: little straight on, nearly all of it at a slant. Looking down it sees the pool, and in that the lamps again.
static float3 ferro2Skin(float3 r, float slant, float sway, float4 lamps, Stops stops, S s) { float dim = 1.0; if (r.y < 0.0) { r.y = -r.y * 0.9; dim = 0.20 + 0.55 * exp(-r.y * 9.0) + 0.25 * pow(1.0 - min(1.0, r.y), 3.0); } return studio2(r, sway, 0.0, lamps, stops, s) * dim * (0.48 + 0.52 * pow(1.0 - slant, 4.0)); }
struct Pool2 { float4 position [[position]]; float4 lamps [[flat]]; };
vertex Pool2 wlFerro2Pool(uint v [[vertex_id]], U u [[buffer(0)]], S s [[buffer(3)]]) { Pool2 o; o.position = float4(float2(float((v << 1) & 2), float(v & 2)) * 2.0 - 1.0, 0.0, 1.0); o.lamps = ferro2Lamps(u, s); return o; }
FRAG(wlFerro2Ground, Pool2) {
    float2 p = at2(in.position, u); Cam c = ferro2Cam(u, s); float3 d = normalize(c.x * p.x * 2.0 + c.y * p.y * 2.0 - c.z * c.focal); float2 behind = p - float2(0.62, 0.16); float3 room = album(stops, 3.0, 0.20) * 0.020 + album(stops, 4.0, 0.50) * 0.075 * exp(-dot(behind, behind) * 2.2) * mix(0.75 + 0.5 * sungNow(s), 1.0, s.state.y), o = room; float back = 1.0; const float4 lamps = mix(float4(4.8, 4.2, 0.42, 0.42), in.lamps, mix(0.42, 1.0, s.state.y));
    if (d.y < -0.002) {
        float far_ = (pool2 - c.eye.y) / d.y; float3 at = c.eye + d * far_; float r = length(at.xz), t = u.time;
        // The pool is never quite flat: slow long swells, and the bass shivers in it near the foot.
        float2 q = at.xz * 1.1; float2 dent = (float2(noise1(q * 1.3 + float2(t * 0.22, 4.0)), noise1(q * 1.3 + float2(9.0, t * 0.19))) - 0.5) * 0.14 + (float2(noise1(q * 6.0 + float2(t * 0.9, 1.0)), noise1(q * 6.0 + float2(3.0, -t * 0.8))) - 0.5) * (0.020 + 0.13 * lowNow(s) * exp(-r * 0.9));
        float3 n = normalize(float3(dent.x, 1.0, dent.y)), e = reflect(d, n); e.y = abs(e.y); float slant = max(0.0, dot(n, -d)); o = studio2(e, u.time * 0.42, 1.0, lamps, stops, s) * (0.055 + 0.60 * pow(1.0 - slant, 4.0)); back = 1.0 - exp(-0.16 * max(0.0, far_ - 6.0));
        // Under the bead it is in its shadow; about its foot lies the light the bead throws down.
        o *= mix(0.30, 1.0, smoothstep(0.60, 1.25, r)); 
        o += album(stops, 0.0, 0.56) * 0.26 * lamps.z * exp(-pow((r - 0.95) * (r > 0.95 ? 0.75 : 2.0), 2.0)) * smoothstep(0.7, -0.9, at.x) + album(stops, 4.0, 0.56) * 0.26 * lamps.w * exp(-pow((r - 1.0) * (r > 1.0 ? 0.75 : 2.0), 2.0)) * smoothstep(-0.6, 1.0, at.x);
    }
    o = mix(o, room, back);   // (where the pool ends one cannot see)
    return finish(o, in.position, u);
}
FRAG(wlFerro2Fragment, Bead2) {
    if (in.deep < 0.0) discard_fragment(); Cam c = ferro2Cam(u, s); float3 eye = c.eye; if (in.under > 0.5) eye.y = 2.0 * pool2 - eye.y;
    float3 n = normalize(in.normal), v = normalize(eye - in.at); float slant = max(0.0, dot(n, v)); float3 r = reflect(-v, n);
    // Deep between the spikes little light gets in.
    float open = mix(0.30, 1.0, smoothstep(0.62, 0.98, length(in.at + float3(0.0, 0.06, 0.0)))); float3 o = ferro2Skin(r, slant, u.time * 0.42, in.lamps, stops, s) * open;
    o += mix(album(stops, 1.0, 0.90), float3(1.0), 0.5) * smoothstep(0.70, 1.0, in.tip) * 1.1 * glint(s, in.own, 0.35);
    if (in.under > 0.5) { float2 q = float2(0.0); q.x = length(v.xz); o *= (0.08 + 0.50 * pow(q.x, 6.0)) * exp(-in.deep * 1.3); }
    float edge = smoothstep(0.0, 0.03, in.deep); half4 f = finish(o * 1.35, in.position, u); return half4(f.rgb * half(edge), half(edge));
}

// MARK: - Piano

// ----------------------------------------------------------------- piano
// An open grand piano that plays by itself. It was shot in Blender with four lamps, each by itself: one low at the left (warm), a
// window at the right (cool), one behind its tail that runs along the strings, one above; and the first three four times over:
// at rest, and with a third of the keys down and of the dampers up (`Piano0`... `Piano3`: warm, cool, tail as square roots).
// `PianoMap` says of every pixel which note it is, how far along its string, and whether it is a key, a pin, a damper or string.
// So each key goes down and each damper comes up by itself, low notes at the left and high ones at the right, as they sound.
constant float3 pianoEye = float3(-0.36, -0.60, 0.62), pianoTo = float3(-0.02, 0.43, 0.06); constant float pianoLens = 18.0 / 29.5, pianoString = 0.150;
static bool pianoBlack(int n) { int k = (n + 9) % 12; return k == 1 || k == 3 || k == 6 || k == 8 || k == 10; }
/// Which of the white keys number `n` is.
static int pianoWhite(int n) { int c = (n + 9) / 12, k = (n + 9) % 12; return c * 7 + (k < 5 ? k / 2 : (k + 1) / 2) - 5; }
static float pianoAt(float n) { return 0.02 + 0.96 * n / 87.0; }
static float pianoLoud(S s, float n) { return bandAt(s, pianoAt(n)); }
/// With no song: soft chords, a few seconds apart. How hard note `n` is held, and how much its string still sings.
static float2 pianoChord(float n, float t) {
    float2 most = 0.0; for (int back = 0; back < 2; back++) {
        float c = floor(t / 3.7) - float(back), age = t - c * 3.7, root = 9.0 + floor(hash1(float2(c, 3.0)) * 17.0); const float up[6] = { 0.0, 12.0, 19.0, 28.0, 36.0, 43.0 };
        for (int k = 0; k < 6; k++) { float at = root + up[k] + floor(hash1(float2(c, float(k) + 7.0)) * 3.0 - 1.0) * (k > 1 ? 2.0 : 0.0) + (k == 3 ? step(0.5, hash1(float2(c, 1.0))) : 0.0), a = age - 0.25 - 0.11 * float(k) - 0.25 * hash1(float2(c, float(k) + 20.0)); if (a < 0.0 || abs(at - n) > 1.6) continue;
            float near = 1.0 - smoothstep(0.35, 0.65, abs(at - n)), held = smoothstep(0.0, 0.11, a) * (1.0 - smoothstep(2.5, 2.75, a)); most = max(most, float2(near * held, (1.0 - smoothstep(0.6, 1.5, abs(at - n))) * smoothstep(0.0, 0.05, a) * exp(-a * 0.9) * (1.0 - smoothstep(2.6, 3.4, a)))); }
    }
    return most;
}
/// How far key `n` is down: those whose note stands out of its neighbours.
static float pianoDown(S s, float n) {
    float x = pianoAt(n), b = bandAt(s, x), round = 0.25 * (bandAt(s, x - 0.024) + bandAt(s, x + 0.024) + bandAt(s, x - 0.048) + bandAt(s, x + 0.048)); return smoothstep(0.015, 0.075, b - round) * smoothstep(0.26, 0.46, b);
}
static float pianoHit(S s, int from, float half_, float end) { float f = 0.0; for (int k = from; k < from + 4; k++) { float4 e = s.hits[k]; if (e.x > end) continue; f = max(f, e.y / max(0.3, smoothstep(0.0, 0.07, e.x)) * exp2(-e.x / half_) * (1.0 - smoothstep(end * 0.65, end, e.x))); } return f * (1.0 - s.state.y); }
struct PianoIn { float4 position [[position]]; float3 warm [[flat]], cool [[flat]], tail [[flat]], above [[flat]]; float hat [[flat]]; uint4 moves [[flat]], d0 [[flat]], d1 [[flat]], d2 [[flat]], d3 [[flat]], d4 [[flat]], d5 [[flat]]; };
/// (`d`: how far each of the 88 keys is down, a byte each: worked out once a frame.)
vertex PianoIn wlPianoVertex(uint v [[vertex_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    PianoIn o; o.position = float4(float2(float((v << 1) & 2), float(v & 2)) * 2.0 - 1.0, 0.0, 1.0); float still = s.state.y, t = u.time; float kick = pianoHit(s, 0, 0.13, 0.45), snare = pianoHit(s, 8, 0.11, 0.38);
    float mid = 0.0; for (int k = 0; k < 6; k++) mid += bandAt(s, 0.31 + 0.08 * float(k)) / 6.0;
    float high = 0.0; for (int k = 0; k < 5; k++) high += bandAt(s, 0.74 + 0.05 * float(k)) / 5.0;
    float3 a = album(stops, 0.0, 0.74), b = album(stops, 1.6, 0.70), c = album(stops, 2.9, 0.68); a /= max(0.35, max(a.x, max(a.y, a.z))); b /= max(0.35, max(b.x, max(b.y, b.z))); c /= max(0.35, max(c.x, max(c.y, c.z)));
    o.warm = mix(a, float3(1.0, 0.86, 0.68), 0.25) * mix(0.17 + 0.78 * mid * (0.25 + mid) + 0.10 * s.vocal, 0.27 + 0.15 * sin(t * 0.61) + 0.05 * sin(t * 1.33), still);
    o.cool = b * mix(0.13 + 0.92 * high * (0.2 + high), 0.26 + 0.11 * sin(t * 0.38 + 2.0), still);
    o.tail = c * mix(0.10 + 0.24 * s.bass * s.bass + 1.75 * kick, 0.20 + 0.14 * sin(t * 0.67 + 4.0), still);
    o.above = mix(album(stops, 1.0, 0.92), float3(1.0), 0.6) * mix(0.02 + 0.24 * snare, 0.02, still); o.hat = pianoHit(s, 16, 0.08, 0.3);
    uint d[24]; for (int k = 0; k < 24; k++) d[k] = 0; for (int n = 0; n < 88; n++) {
        float2 q = still > 0.01 ? pianoChord(float(n), t) : float2(0.0); float down = pianoDown(s, float(n));
        d[n / 4] |= uint(255.0 * saturate(mix(down, q.x, still)) + 0.5) << (8 * (n % 4)); }
    o.d0 = uint4(d[0], d[1], d[2], d[3]); o.d1 = uint4(d[4], d[5], d[6], d[7]); o.d2 = uint4(d[8], d[9], d[10], d[11]); o.d3 = uint4(d[12], d[13], d[14], d[15]); o.d4 = uint4(d[16], d[17], d[18], d[19]); 
    // Which of the 52 white keys move, or have a black one beside them that does (a bit each; z, w: and those next to them): only there a key has to be worked out.
    uint near_[4] = { 0, 0, 0, 0 }; for (int n = 0; n < 88; n++) if ((d[n / 4] >> (8 * (n % 4))) & 255u) { int first = pianoWhite(n), last = first + (pianoBlack(n) ? 1 : 0); for (int w = max(0, first - 1); w <= min(51, last + 1); w++) { near_[2 + w / 32] |= 1u << (w % 32); if (w >= first && w <= last) near_[w / 32] |= 1u << (w % 32); } }
    o.d5 = uint4(d[20], d[21], 0, 0); o.moves = uint4(near_[0], near_[1], near_[2], near_[3]); return o;
}
/// (Chosen, not looked up: an array read by number lies in slow memory.)
static float pianoByte(thread const uint4 *b, int n, float whole) { n = clamp(n, 0, 87); uint4 q = n < 48 ? (n < 16 ? b[0] : n < 32 ? b[1] : b[2]) : (n < 64 ? b[3] : n < 80 ? b[4] : b[5]); int c = (n >> 2) & 3; return float(((c < 2 ? (c < 1 ? q.x : q.y) : (c < 3 ? q.z : q.w)) >> uint(8 * (n & 3))) & 255u) / whole; }
// ---- the keys themselves, worked out from their measures (piano.py): which of them a line of sight meets first, however far each is down.
// A pressed key used to be a fade between the picture with it up and the one with it down: two see-through keys at once. Now it is the one
// key, moved: the dot's place on the key says where to look for it in the picture at rest, and where in the one with it down.
constant float pianoWide = 0.02345, pianoLow = -0.6097, pianoNotch = 0.0505, pianoAxis = 0.40, pianoTurn = 0.028;     // a white key's width, where the first begins, how far back the black ones begin, the axis they turn about, how far they turn
constant float3 pianoAhead = float3(0.278530, 0.843781, -0.458754), pianoSide = float3(0.949601, -0.313461, 0.000000), pianoHigh = float3(0.143801, 0.435634, 0.888563);
static float2 pianoSeen(float3 p) { float3 w = p - pianoEye; float z = dot(w, pianoAhead) * 2.0 * pianoLens; return float2(0.5 + dot(w, pianoSide) / z, 0.5 - dot(w, pianoHigh) / z * (16.0 / 9.0)); }
static float3 pianoRay(float2 uv) { float2 q = (uv - 0.5) * 2.0 * pianoLens; return pianoAhead + pianoSide * q.x - pianoHigh * q.y * (9.0 / 16.0); }
constant int pianoUp[7] = { 0, 2, 4, 5, 7, 9, 11 }; constant float pianoOff[7] = { -0.0028, 0.0028, 0.0, -0.0038, 0.0, 0.0038, 0.0 };
/// The note of white key `w`, and of the black one after it: -1 where there is none; `x`: where its middle is.
static int pianoNote(int w) { return (w + 5) / 7 * 12 + pianoUp[(w + 5) % 7] - 9; }
static int pianoAfter(int w, thread float &x) { int g = (w + 5) % 7; if (w < 0 || w > 50 || g == 2 || g == 6) return -1; x = pianoLow + pianoWide * float(w + 1) + pianoOff[g]; return pianoNote(w) + 1; }
/// A place on a key at rest, when the key is `down`; and the other way round.
static float3 pianoSunk(float3 p, float down) { float a = down * pianoTurn, c = 1.0 - 0.5 * a * a; p.y -= pianoAxis; return float3(p.x, pianoAxis + c * p.y - a * p.z, a * p.y + c * p.z); }
static float3 pianoRaised(float3 p, float down, float axis) { float a = down * pianoTurn, c = 1.0 - 0.5 * a * a; p.y -= axis; return float3(p.x, axis + c * p.y + a * p.z, -a * p.y + c * p.z); }
/// What a line of sight meets: `kind` 0 nothing (a gap), 1 a white key, 2 a black one, 3 the rail before them, 4 the felt and the board behind them; `face` 0 its top, 1 its front, 2 a side; `at`: where, on the key at rest.
struct PianoMet { int kind, note, white, face; float3 at; float far; };
static void pianoClip(float from, float along, int face, thread float &in, thread float &out, thread int &which) { float t = -from / along; if (along < 0.0) { if (t > in) { in = t; which = face; } } else out = min(out, t); }
static PianoMet pianoMeet(float3 d, thread const uint4 *downs) {
    PianoMet m; m.kind = 0; m.note = -1; m.white = 0; m.face = 0; m.at = 0.0; m.far = 1e3; float3 o = pianoEye; float to = -o.z / d.z; int mid = int(floor((o.x + d.x * to - pianoLow) / pianoWide)); m.white = clamp(mid, 0, 51);
    // The rail before them, the red felt and the board behind them hold still.
    float t = 0.0, z = 0.0, rail = ((o.z + 0.006) * d.y - (o.y + 0.008) * d.z) / length(d.yz) - 0.006; m.note = pianoNote(m.white);      // (the rail's edge is round, 6 mm)
    t = (0.1515 - o.y) / d.y; z = o.z + d.z * t; if (z > -0.0025) { if (z > 0.0035) { t = (0.0035 - o.z) / d.z; if (o.y + d.y * t > 0.1575) t = (0.158 - o.y) / d.y; } m.far = t; m.kind = 4; m.at = o + d * t; }
    // Only these can be met: the white key it falls on, the next one where that has gone down or in the gap between, and the black ones at both sides.
    int step_ = d.x < 0.0 ? -1 : 1; float2 fall = o.xy + d.xy * to; float inside = (fall.x - pianoLow) / pianoWide - float(mid); bool sunk = mid < 0 || mid > 51 || pianoByte(downs, pianoNote(clamp(mid, 0, 51)), 255.0) > 0.002 || (step_ > 0 ? inside > 0.95 : inside < 0.05);
    // (The loops here stay loops: laid out one after the other they are slower.)
#pragma clang loop unroll(disable)
    for (int j = 0; j < (sunk ? 2 : 1); j++) {
        int w = mid + j * step_; if (w < 0 || w > 51) continue; float x, before = 0.0, edge = pianoLow + pianoWide * float(w); int black_ = pianoAfter(w, x), left = pianoAfter(w - 1, before);
        int n = pianoNote(w); float down = pianoByte(downs, n, 255.0); float3 p = pianoRaised(o, down, pianoAxis), e = pianoRaised(d, down, 0.0);
        float2 part[2] = { float2(edge + 0.0005, edge + pianoWide - 0.0005), float2(left >= 0 ? before + 0.0068 : edge + 0.0005, black_ >= 0 ? x - 0.0068 : edge + pianoWide - 0.0005) };
#pragma clang loop unroll(disable)
        for (int k = fall.y > pianoNotch + 0.001 ? 1 : 0; k < (fall.y - 0.035 * d.y / d.z < pianoNotch ? 1 : 2); k++) { float in = 0.0, out = m.far; int face = 0; pianoClip(p.z, e.z, 0, in, out, face); pianoClip((k == 0 ? 0.0 : pianoNotch) - p.y, -e.y, 1, in, out, face); pianoClip(p.y - (k == 0 ? pianoNotch : 0.158), e.y, 1, in, out, face); pianoClip(part[k].x - p.x, -e.x, 2, in, out, face); pianoClip(p.x - part[k].y, e.x, 2, in, out, face); pianoClip(-0.020 - p.z, -e.z, 0, in, out, face);
            if (in < out && in > 0.0 && in < m.far) { m.kind = 1; m.note = n; m.white = w; m.face = face; m.at = p + e * in; m.far = in; } }
    }
    float2 lean_ = d.x / -d.z * float2(0.0130, -0.0240); if (fall.y > 0.030)
#pragma clang loop unroll(disable)
    for (int w = mid - 1; w <= mid; w++) {
        float x; int black_ = pianoAfter(w, x); if (black_ < 0 || max(fall.x - lean_.x, fall.x - lean_.y) < x - 0.0060 || min(fall.x - lean_.x, fall.x - lean_.y) > x + 0.0060) continue;     // (it passes clear of that one)
        float down = pianoByte(downs, black_, 255.0); float3 p = pianoRaised(o, down, pianoAxis), e = pianoRaised(d, down, 0.0); float in = 0.0, out = m.far, lean = 0.0420, slope = 0.2731; int face = 0;
        pianoClip(p.z - 0.0118 - 0.0059 * (p.y - 0.057), e.z - 0.0059 * e.y, 0, in, out, face); pianoClip(0.0570 - slope * (0.0118 - p.z) - p.y, slope * e.z - e.y, 1, in, out, face); pianoClip(p.y - 0.158, e.y, 1, in, out, face);
        pianoClip(x - 0.0046 - lean * (0.0118 - p.z) - p.x, lean * e.z - e.x, 2, in, out, face); pianoClip(p.x - x - 0.0046 - lean * (0.0118 - p.z), e.x + lean * e.z, 2, in, out, face); pianoClip(-0.012 - p.z, -e.z, 0, in, out, face);
        if (in < out && in > 0.0 && in < m.far) { m.kind = 2; m.note = black_; m.white = w; m.face = face; m.at = p + e * in; m.far = in; }
    }
    if (rail < 0.0) { m.kind = 3; m.white = clamp(mid, 0, 51); m.at = float3(0.0, 0.0, rail); }
    return m;
}
/// How far place `p` is clear of the black key at `x` standing at rest before it: past its top edge, and past its front. Behind it both are under 0.
static float2 pianoClear(float3 p, float3 d, float x) { float r = d.x / -d.z, side = r < 0.0 ? -1.0 : 1.0; r = side * max(0.02, abs(r)); float high = (p.x - x - side * 0.0051) / r; if (high < 0.0) return 1.0; return float2((high - (0.0118 - p.z)) * abs(r), 0.0570 - 0.2731 * (0.0118 - p.z - high) - p.y + d.y / -d.z * high); }
typedef array<texture2d<float>, 7> PianoPics;
constexpr sampler pianoFine(filter::linear, mip_filter::linear, address::clamp_to_edge);
/// How loud note `n` sounds (asked for where it is needed: carried along for all 88 it made every dot of the picture slower).
static float pianoRings(S s, int n) { return min(1.27, crisp(pianoLoud(s, float(clamp(n, 0, 87))))); }
/// Picture `lot` (0 at rest, 1 and 2 every other white key down, 3 the black ones).
static float3 pianoPic(PianoPics pic, int lot, float2 uv, gradient2d there) { return lot == 0 ? pic[0].sample(pianoFine, uv, there).rgb : lot == 1 ? pic[1].sample(pianoFine, uv, there).rgb : lot == 2 ? pic[2].sample(pianoFine, uv, there).rgb : pic[3].sample(pianoFine, uv, there).rgb; }
/// (Looked for beside its place, a picture is taken softer, or its grain would be drawn out into threads.)
static gradient2d pianoWider(gradient2d there, float by) { by = 1.0 + clamp(by, 0.0, 5.0); return gradient2d(there.dPdx * by, there.dPdy * by); }
/// What stands behind a black key in a picture is taken from beside it: `x` to its open side or `y` towards you, the nearer of the two (`ahead`: how much of the second), and `lost` where neither is near. `by`: how far that is.
struct PianoBeside { float x, y, ahead, lost, by; };
static PianoBeside pianoBeside(float2 clear_, float side, float room, float soft) {
    PianoBeside b; float2 need = max(0.0, soft - clear_); if (min(need.x, need.y) <= 0.0) need = 0.0; float over = smoothstep(0.0, 0.002, need.x - room);
    b.x = side * min(need.x, room); b.y = -need.y; b.ahead = need.x > 0.0 ? max(over, 1.0 - smoothstep(0.7, 1.4, need.y / need.x)) : 0.0; b.lost = over * smoothstep(0.01, 0.02, need.y); b.by = min(need.x, need.y); return b;
}
/// The light of the three lamps on what `m` met at `uv` (`tone`: its colour, `up`: the light from above).
static float3 pianoLight(PianoMet m, float2 uv, float3 d, float soft, thread const uint4 *downs, PianoPics pic, gradient2d there, thread float3 &tone, thread float &up) {
    float side = d.x < 0.0 ? -1.0 : 1.0, x0 = 0.0, x1 = 0.0; int w = m.white, lot = 1 + w % 2, other = 3 - lot, n0 = pianoAfter(w - 1, x0), n1 = pianoAfter(w, x1); float3 p = m.at, c; float edge = pianoLow + pianoWide * float(w);
    float b0 = n0 >= 0 ? pianoByte(downs, n0, 255.0) : 0.0, b1 = n1 >= 0 ? pianoByte(downs, n1, 255.0) : 0.0; const float3 ivory = float3(0.595, 0.583, 0.553);
    if (m.kind != 1 && m.kind != 2) {   // what holds still, and the gaps
        float down = pianoByte(downs, pianoNote(w), 255.0); c = pianoPic(pic, 0, uv, there); tone = pic[5].sample(pianoFine, uv, there).rgb; up = pic[4].sample(pianoFine, uv, there).x; if (m.kind == 4 && p.z > 0.0125) return c;
        if (down > 0.004 && m.kind != 0 && (m.kind != 4 || p.z < 0.0035)) c = mix(c, pianoPic(pic, lot, uv, there), down);
        if (m.kind == 4) { float b = abs(p.x - x0) < abs(p.x - x1) ? b0 : b1; if (b > 0.004) c = mix(c, pianoPic(pic, 3, uv, there), saturate(b * 6.0) * smoothstep(0.0075, 0.0055, min(n0 >= 0 ? abs(p.x - x0) : 1.0, n1 >= 0 ? abs(p.x - x1) : 1.0))); }
        return c;
    }
    float down = pianoByte(downs, m.note, 255.0);
    if (m.kind == 1) {
        float w0 = w > 0 ? pianoByte(downs, pianoNote(w - 1), 255.0) : 0.0, w1 = w < 51 ? pianoByte(downs, pianoNote(w + 1), 255.0) : 0.0, before = side > 0.0 ? w0 : w1; bool any = side > 0.0 ? n0 >= 0 : n1 >= 0; float x = side > 0.0 ? x0 : x1, black_ = side > 0.0 ? b0 : b1, near = saturate((p.x - edge) / pianoWide), far_ = side > 0.0 ? edge + pianoWide - 0.0015 : edge + 0.0015;
        if (m.face == 1 && p.y < 0.01) { float room = 0.0030; p.x = clamp(p.x, edge + room, edge + pianoWide - room); }     // (its front from inside its round corners: in the pictures they shine into the gap)
        float2 at = pianoSeen(p); c = pianoPic(pic, 0, at, there); tone = pic[5].sample(pianoFine, at, there).rgb; float3 rest = c, open_ = mix(p, float3(clamp(p.x, edge + 0.0025, edge + pianoWide - 0.0025), min(p.y, 0.140), p.z), saturate(down * 6.0)); up = pic[4].sample(pianoFine, pianoSeen(open_), there).x;
        // What the black key before it covers at rest is seen only in the picture with the black ones down; its shadow there, as beside it.
        float2 clear_ = any ? pianoClear(p, d, x) : float2(1.0); float past = max(smoothstep(0.2 * soft, 1.2 * soft, clear_.x), smoothstep(0.2 * soft, 1.2 * soft, clear_.y));
        if (m.face == 2) {   // its side: seen when the key before it has gone down
            // (Behind the black key beyond that one no picture shows it: the nearest of it that is seen, higher up, stands for it.)
            if (before > 0.004) { float x2 = 0.0; float3 q = p; if ((side > 0.0 ? pianoAfter(w - 2, x2) : pianoAfter(w + 1, x2)) >= 0) { float2 k = pianoClear(p, d, x2); if (k.y < soft) q.z = max(p.z, min(p.z < -0.0024 ? -0.0030 : -0.0004, p.z + max(0.0, 2.2 * soft - k.x) / max(0.3, abs(d.x / d.z)))); } c = mix(c, pianoPic(pic, other, pianoSeen(q), there), saturate(before * 6.0)); } if (p.y > pianoNotch && black_ > 0.004) c = mix(c, pianoPic(pic, 3, at, there), mix(saturate(black_ * 6.0), black_, past) * (1.0 - saturate(before * 6.0) * smoothstep(0.0, -0.0012, p.z))); tone = mix(mix(tone, ivory, max(smoothstep(0.0, -0.0012, p.z), 1.0 - past)), float3(0.720, 0.568, 0.400), smoothstep(-0.0024 + 0.5 * soft, -0.0024 - 0.5 * soft, p.z)); return c * (1.0 - 0.85 * saturate(4.0 * (down - before))); }     // (white on bare wood; lower than the key before it, it is seen only through the gap, in the dark)
        // What counts for a shadow is how much lower a key lies than the one beside it: two that are down together look as two at rest.
        if (max(b0, b1) > 0.004) { float3 q = pianoPic(pic, 3, at, there), much = max(0.0, float3(b0, b1, mix(b0, b1, near)) - down), then = c + (q - rest) * much;
            if (past < 1.0 && black_ > 0.004) { PianoBeside b = pianoBeside(clear_, side, max(0.0, side * (far_ - p.x)), 1.6 * soft); gradient2d wide = pianoWider(there, b.by / soft); float3 shade = 0.0, none = q * (side > 0.0 ? float3(-0.88, 0.0, 0.0) : float3(0.0, -0.6, 0.0));
                if (b.ahead < 1.0) { float2 a = pianoSeen(float3(p.x + b.x, p.yz)); shade += (pianoPic(pic, 0, a, wide) - pianoPic(pic, 3, a, wide)) * (1.0 - b.ahead); } if (b.ahead > 0.0) { float2 a = pianoSeen(float3(p.x, p.y + b.y, p.z)); shade += (pianoPic(pic, 0, a, wide) - pianoPic(pic, 3, a, wide)) * b.ahead; }
                float3 hid = q + (1.0 - much) * mix(shade, none, b.lost); past = mix(1.0, past, saturate(black_ * 8.0)); then = mix(hid, then, past); tone = mix(ivory, tone, past); up = mix(0.6 * max(q.x, q.y), up, past); }
            c = then; }
        if (max(w0, w1) > 0.004) c += (pianoPic(pic, other, at, there) - rest) * max(0.0, float3(w0, w1, mix(w0, w1, near)) - down);
        if (down > 0.004) { float3 q = pianoSunk(p, 1.0); float back = smoothstep(0.047, 0.057, p.y), room = max(0.0, side * (far_ - q.x)); PianoBeside b; b.x = b.y = b.ahead = b.lost = b.by = 0.0; if (any) b = pianoBeside(pianoClear(q, d, x), side, room, 1.2 * soft);
            if (!any || p.y < pianoNotch) { float need = max(0.0, soft - side * (q.x - d.x / d.z * q.z - (side > 0.0 ? edge : edge + pianoWide))); if (need > b.by) { b.x = side * min(need, room); b.ahead = 0.0; b.lost = smoothstep(0.0, 0.002, need - room); b.by = need; } }
            gradient2d wide = pianoWider(there, b.by / soft); float3 own = 0.0; if (b.ahead < 1.0) { float3 a = float3(b.x, 0.0, 0.0); own += (pianoPic(pic, lot, pianoSeen(q + a), wide) - (b.by > 0.0 ? pianoPic(pic, 0, pianoSeen(p + a), wide) : rest)) * (1.0 - b.ahead); } if (b.ahead > 0.0) { float3 a = float3(0.0, b.y, 0.0); own += (pianoPic(pic, lot, pianoSeen(q + a), wide) - pianoPic(pic, 0, pianoSeen(p + a), wide)) * b.ahead; }
            c += own * (1.0 - b.lost) * max(0.0, float3(down - mix(w0, n0 >= 0 ? b0 : w0, back), down - mix(w1, n1 >= 0 ? b1 : w1, back), down)); float under = smoothstep(0.1505, 0.1515, p.y); if (under > 0.0) c = mix(c, pianoPic(pic, lot, pianoSeen(q), there), under); tone = mix(tone, ivory, under); }
        return max(c, 0.0);
    }
    // A black one. Its picture is looked for a hair inside its edges, or the white beside it comes along.
    float half_ = 0.0046 + 0.0420 * (0.0118 - p.z), front = 0.0570 - 0.2731 * (0.0118 - p.z), room = min(soft, 0.0022); if (m.face != 2) { float inner = m.face == 1 ? max(room, 0.0018) : room; p.x = clamp(p.x, x1 - half_ + inner, x1 + half_ - inner); } if (m.face != 1) p.y = max(p.y, front + room);
    int by = m.face == 1 ? (p.x < edge + pianoWide ? w : w + 1) : side > 0.0 ? w : w + 1; float gone = pianoByte(downs, pianoNote(min(by, 51)), 255.0); if (m.face != 0) p.z = mix(max(p.z, room), p.z, saturate(gone * 6.0));
    float2 at = pianoSeen(p); c = pianoPic(pic, 0, at, there); float over = smoothstep(0.0, 0.001, p.z); tone = mix(float3(0.577), pic[5].sample(pianoFine, at, there).rgb, over); up = pic[4].sample(pianoFine, pianoSeen(float3(p.xy, max(p.z, 0.001))), there).x;
    // (Far to the right one black key stands before the next, too.)
    if (m.face != 0) { float x; int n = side > 0.0 ? n0 : pianoAfter(w + 1, x); if (side > 0.0) x = x0; float b = n >= 0 ? pianoByte(downs, n, 255.0) : 0.0; if (b > 0.004) { float2 k = pianoClear(p, d, x); float hid = 1.0 - max(smoothstep(0.2 * soft, 1.2 * soft, k.x), smoothstep(0.2 * soft, 1.2 * soft, k.y)); if (hid > 0.0) { float3 q = pianoSunk(p, 1.0); q.z = max(q.z, room); c = mix(c, pianoPic(pic, 3, pianoSeen(q), there), hid * saturate(b * 8.0)); tone = mix(tone, float3(0.577), hid); } } }
    if (m.face != 0 && gone > 0.004) c = mix(c, pianoPic(pic, 1 + by % 2, at, there), mix(saturate(gone * 6.0), gone, smoothstep(0.0, 0.002, p.z)));
    if (down > 0.004) { float3 q = pianoSunk(p, 1.0); float seen_ = m.face == 0 ? 1.0 : smoothstep(-0.0005, 0.0015, q.z); if (m.face != 0) q.z = max(q.z, room); c = mix(c, pianoPic(pic, 3, pianoSeen(q), there), down * seen_); }
    return c;
}
constant float2 pianoLook[3] = { float2(0.375, -0.125), float2(-0.375, 0.125), float2(0.0) }, pianoRound[4] = { float2(-0.4, -1.2), float2(1.2, -0.4), float2(-1.2, 0.4), float2(0.4, 1.2) };
/// Does `m` lie well inside a key's top, with no edge of any key within `near_`?
static bool pianoInside(PianoMet m, float3 d, float near_) {
    float x0 = 0.0, x1 = 0.0; if (m.kind == 2) { pianoAfter(m.white, x1); if (m.at.y > 0.146 || m.at.y < 0.0570 + 2.0 * near_) return false; return m.face == 0 ? abs(m.at.x - x1) < 0.0046 - near_ : m.face == 2 && m.at.z < 0.0118 - 1.2 * near_ && pianoEye.z + d.z * m.far > 1.5 * near_; }     // (or a black one's, or its side)
    if (m.kind != 1 || m.face != 0) return false; float edge = pianoLow + pianoWide * float(m.white); int n0 = pianoAfter(m.white - 1, x0), n1 = pianoAfter(m.white, x1); float3 p = m.at; bool back = p.y > pianoNotch;
    float lo = p.x - (back && n0 >= 0 ? x0 + 0.0068 : edge + 0.0005), hi = (back && n1 >= 0 ? x1 - 0.0068 : edge + pianoWide - 0.0005) - p.x, away = min(min(lo, hi), 0.6 * min(p.y, 0.148 - p.y)); if (n0 >= 0 || n1 >= 0) away = min(away, 0.6 * abs(p.y - pianoNotch)); if (away < near_) return false;
    bool right = d.x >= 0.0; if (right ? n0 < 0 : n1 < 0) return true; float2 k = pianoClear(p, d, right ? x0 : x1); return max(k.x, 0.6 * k.y) > near_ && (k.x > near_ || k.y > 0.0) && min(abs(k.x), 0.6 * abs(k.y)) > (max(k.x, k.y) >= 1.0 ? -1.0 : 0.0);
}
/// The keys at `uv`: three looks to a dot (two where both find the same), so that a key's edge is as soft at every height as the picture's own; further off, as blurred.
static float4 pianoKeys(float2 uv, float2 dot_, uint4 moves, float still, float3 warm, float3 cool, float3 tail, float3 above, thread const uint4 *downs, S s, PianoPics pic, gradient2d there) {
    float3 mid = pianoRay(uv), here = pianoEye - mid * (pianoEye.z / mid.z); if (here.y < -0.013 || here.y > 0.176 || abs(here.x) > 0.612) return 0.0;
    float away = dot(here - pianoEye, pianoAhead), blur = 0.00404 * abs(away - 0.95) / away; float2 wide = max(dot_, float2(1.0, 16.0 / 9.0) * blur * 0.8); float soft = max(0.0006, blur * 0.7 * away * 1.22);
    int w = int(floor((here.x - pianoLow) / pianoWide));
    uint2 part = w < 32 ? moves.xz : moves.yw; bool near_ = w >= 0 && w < 52 && ((part.y >> uint(w & 31)) & 1u), beside = near_ && ((part.x >> uint(w & 31)) & 1u);     // (`beside`: it moves, or a black one next to it; before those only the key itself counts)
    float rail = here.y > 0.0 ? 1.0 : ((pianoEye.z + 0.006) * mid.y - (pianoEye.y + 0.008) * mid.z) / length(mid.yz) - 0.006;     // (the black rail before them holds still)
    if (w >= 0 && w < 52 && !(near_ && rail > -0.0015 && (here.y < 0.001 || (beside && (here.y > 0.040 || pianoByte(downs, pianoNote(w), 255.0) > 0.0))))) {     // where nothing moves, the picture at rest is right, and the map says whose light it is
        constexpr sampler exact(filter::nearest, address::clamp_to_edge); float3 c = pic[0].sample(pianoFine, uv, there).rgb, tone = pic[5].sample(pianoFine, uv, there).rgb; float up = pic[4].sample(pianoFine, uv, there).x, much = 0.0, own = 1.0; float3 rest = c; float along = saturate((here.x - pianoLow) / pianoWide - float(w));
        if (near_) { float a = w > 0 ? pianoByte(downs, pianoNote(w - 1), 255.0) : 0.0, b = w < 51 ? pianoByte(downs, pianoNote(w + 1), 255.0) : 0.0; if (max(a, b) > 0.004) c += (pianoPic(pic, 2 - w % 2, uv, there) - rest) * float3(a, b, mix(a, b, along)); }
        if (beside) { float x; int n0 = pianoAfter(w - 1, x), n1 = pianoAfter(w, x); float a = n0 >= 0 ? pianoByte(downs, n0, 255.0) : 0.0, b = n1 >= 0 ? pianoByte(downs, n1, 255.0) : 0.0; c = max(0.0, c + (pianoPic(pic, 3, uv, there) - rest) * float3(a, b, mix(a, b, along))); }     // (the light that a key beside it lets by)
        if (here.y < 0.1515) own = mix(mix(0.16 + 1.45 * pianoRings(s, pianoNote(w)), 0.80, still), 1.0, smoothstep(-0.0005, -0.0030, rail));
        float4 a = pic[6].gather(exact, uv, int2(0), component::x), z = pic[6].gather(exact, uv, int2(0), component::z); float2 f = fract(uv * float2(pic[6].get_width(), pic[6].get_height()) - 0.5); float4 share = float4((1.0 - f.x) * f.y, f.x * f.y, f.x * (1.0 - f.y), (1.0 - f.x) * (1.0 - f.y)); int4 n = int4(a * 88.0); bool4 key = abs(z - 0.25) < 0.05;
        float first = pianoRings(s, n.x); float4 loud = first; if (any(n != n.x)) loud = float4(first, pianoRings(s, n.y), pianoRings(s, n.z), pianoRings(s, n.w)); much = dot(share, select(float4(own), mix(0.16 + 1.45 * loud, 0.80, still), key));
        c *= c; up *= up; tone *= tone * 3.0; c = c * c / (c + 0.012); up = up * up / (up + 0.02); return float4((c.x * warm + c.y * cool + c.z * tail + up * above) * tone * much, 1.0); }
    // (Two different faces to a dot, no more: a third is as good as never there.)
    float3 d = pianoRay(uv + pianoLook[0] * wide); PianoMet a = pianoMeet(d, downs), b = a; float much_a = 1.0, much_b = 0.0;
    if (here.y > 0.0 && pianoInside(a, mid, max(soft, away * 1.22 * dot_.x))) { if (a.face == 0) a.at.xy += pianoEye.z * (d.xy / d.z - mid.xy / mid.z); }     // well inside a white key's top one look is enough: the middle one
    else for (int i = 1; i < 3 && (i < 2 || much_b > 0.0); i++) {
        PianoMet q = pianoMeet(pianoRay(uv + pianoLook[i] * wide), downs); if (q.note == a.note && q.face == a.face && q.kind == a.kind) { a.at += q.at; much_a += 1.0; } else if (much_b == 0.0) { b = q; much_b = 1.0; } else if (q.note == b.note && q.face == b.face && q.kind == b.kind) { b.at += q.at; much_b += 1.0; }
    }
    float3 sum = 0.0;
#pragma clang loop unroll(disable)
    for (int k = 0; k < (much_b > 0.0 ? 2 : 1); k++) {
        PianoMet m = a; float share = much_a; if (k == 1) { m = b; share = much_b; } m.at /= share; float3 tone; float up; float3 c = pianoLight(m, uv, mid, soft, downs, pic, there, tone, up); c *= c; up *= up; tone *= tone * 3.0; c = c * c / (c + 0.012); up = up * up / (up + 0.02);
        float loud = pianoRings(s, m.note), mine = pianoByte(downs, m.note, 255.0), much = mix(0.16 + 1.45 * loud, 0.80, still) + 1.1 * mine; if (m.kind == 4) much = 1.0; else if (m.kind == 3) much = mix(much, 1.0, smoothstep(-0.0005, -0.0030, m.at.z)); sum += (c.x * warm + c.y * cool + c.z * tail + up * above) * tone * much * share; }
    return float4(sum / (much_a + much_b), 1.0);
}
/// The dampers at `uv`: each is one block that rises. Its picture at rest and the one where it is up are laid on each other where it stands now; `rgb`: its light, `w`: how much of the dot it covers.
static float4 pianoDampers(float2 uv, float2 rise, float still, float kick, float3 warm, float3 cool, float3 tail, float3 above, thread const uint4 *downs, S s, PianoPics pic, gradient2d there, thread int &left) {
    constexpr sampler exact(filter::nearest, address::clamp_to_edge); float2 dot_ = 1.0 / float2(pic[6].get_width(), pic[6].get_height()); 
    float4 sum = 0.0; int seen_[3] = { -1, -1, -1 }; left = 0; float iron = 0.0; { float4 y = pic[6].gather(exact, uv, int2(0), component::y), z = pic[6].gather(exact, uv, int2(0), component::z); iron = dot(float4(y > 0.9 && z < 0.1), 0.25); }
#pragma clang loop unroll(disable)
    for (int i = 0; i < 4; i++) { float3 b = pic[6].sample(exact, uv + pianoRound[i] * dot_ * 2.0, level(0.0)).rgb; if (abs(b.z - 0.75) < 0.05) { int k = int(b.x * 88.0); if (max(pianoByte(downs, k, 255.0), k < 20 ? kick : 0.0) > 0.01) left = 1 + k % 3; } }
    if (iron > 0.99) return 0.0;
#pragma clang loop unroll(disable)
    for (int i = 0; i < 3; i++) {
        float3 a = pic[6].sample(exact, uv - rise * 0.5 * float(i), level(0.0)).rgb; if (abs(a.z - 0.75) > 0.05) continue; int k = int(round(a.x * 88.0 - 0.5)); if (k == seen_[0] || k == seen_[1]) continue; seen_[i] = k;
        float mine = max(pianoByte(downs, k, 255.0), k < 20 ? kick : 0.0); if (i > 0 && mine < 0.004) continue; float2 at = uv - rise * mine; float there_ = 0.0; float2 inner = 0.0; for (int j = 0; j < 4; j++) { float3 b = pic[6].sample(exact, at + pianoRound[j] * dot_, level(0.0)).rgb; if (abs(b.z - 0.75) < 0.05 && abs(b.x - a.x) < 0.004) { there_ += 0.25; inner += pianoRound[j]; } } if (there_ <= 0.0) continue; there_ = min(there_, 1.0 - sum.w);
        inner *= 0.8 * dot_; at += inner;     // (its edge is taken from a hair inside, or what lay behind it comes along)
        float3 c = pianoPic(pic, 0, at, there), tone = pic[5].sample(pianoFine, at, there).rgb; float up = pic[4].sample(pianoFine, at, there).x; if (mine > 0.004) c = mix(c, pianoPic(pic, 1 + k % 3, uv + rise * (1.0 - mine) + inner, there), mine);
        c *= c; up *= up; tone *= tone * 3.0; c = c * c / (c + 0.012); up = up * up / (up + 0.02); float loud = pianoRings(s, k); sum += float4((c.x * warm + c.y * cool + c.z * tail + up * above) * (mix(0.45 + 1.1 * loud, 1.0, still) + 1.4 * pianoByte(downs, k, 255.0)) * tone, 1.0) * there_;
    }
    return sum * (1.0 - iron);
}
fragment half4 wlPianoBackground(PianoIn in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], array<texture2d<float>, 7> pic [[texture(0)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge), exact(filter::nearest, address::clamp_to_edge);
    float wide = u.size.x / u.size.y, own = 16.0 / 9.0; float2 p = at2(in.position, u), uv = float2(p.x, -p.y) / float2(own, 1.0); float zoom = min(1.0, own / wide); uv = uv * zoom + float2(wide < own ? mix(0.5, 0.36, smoothstep(1.6, 0.8, wide)) : 0.5, wide > own ? mix(0.60, 0.5, zoom) : 0.5);
    float still = s.state.y; gradient2d there = gradient2d(dfdx(uv), dfdy(uv));
    const uint4 downs[6] = { in.d0, in.d1, in.d2, in.d3, in.d4, in.d5 };
    float3 warm = in.warm, cool = in.cool, tail = in.tail;
    // The lamp stands at the left, the window at the right: each fades towards the other's side.
    warm *= mix(1.35, 0.30, smoothstep(0.05, 0.95, uv.x + 0.25 * (uv.y - 0.5))); cool *= mix(0.45, 1.35, smoothstep(0.10, 0.90, uv.x));
    // The window's light comes through a curtain that moves.
    cool *= 0.25 + 1.45 * noise1(float2(uv.x * 2.6 + uv.y * 0.9 - u.time * 0.16, uv.y * 1.3 + u.time * 0.07)); warm *= 0.62 + 0.76 * noise1(float2(uv.x * 1.7 - uv.y * 0.7 + u.time * 0.12, uv.y * 0.9 + u.time * 0.06 + 40.0));
    warm *= 1.30;
    float4 keys = pianoKeys(uv, abs(float2(there.dPdx.x, there.dPdy.y)), in.moves, still, warm, cool, tail, in.above, downs, s, pic, there); if (keys.w > 0.5) return finish(keys.rgb * 1.45, in.position, u);
    // The strings, the pins and the dampers over them.
    float3 map = pic[6].sample(exact, uv).rgb; int kind = int(map.z * 4.0 + 0.5); float n = map.x * 88.0 - 0.5, loud = 0.0; float3 ray = pianoRay(uv), high = pianoEye + ray * ((0.164 - pianoEye.z) / ray.z); float4 block = 0.0; int left = 0; float2 from = uv;
    float lean = high.x + 0.35;     // (they stand in two rows: the low ones further back)
    if ((high.x > -0.594 && high.x < -0.284 && high.y > 0.628 - 0.055 * lean && high.y < 0.778 - 0.065 * lean) || (high.x > -0.36 && high.x < 0.51 && high.y > 0.5185 - 0.055 * lean && high.y < 0.655 - 0.077 * lean)) { float2 rise = pianoSeen(high + float3(0.0, 0.0, 0.0070)) - pianoSeen(high); block = pianoDampers(uv, rise, still, 0.9 * min(1.0, s.kick * 1.3) * (1.0 - still), warm, cool, tail, in.above, downs, s, pic, there, left);
        // Where a damper stood, the strings that it uncovers look like those just before it.
        if (left > 0) { float3 a = pic[6].sample(exact, uv - rise * 1.35).rgb; if (abs(a.z - 0.75) > 0.05) { from = uv - rise * 1.35; map = a; kind = int(map.z * 4.0 + 0.5); n = map.x * 88.0 - 0.5; } } }
    if (block.w > 0.99) return finish(block.rgb * 1.45, in.position, u);
    float3 c = pianoPic(pic, left, uv, there), lines = pic[4].sample(fine, from, there).rgb, tone = pic[5].sample(fine, from, there).rgb; float up = lines.x; lines *= lines; tone *= tone * 3.0;
    // (A string is softer than the map: beside it, where its light still reaches, it is asked for once more a little further on.)
    if (kind == 0 && lines.y > 0.02) for (int i = 0; i < 4 && kind != 4; i++) { float3 a = pic[6].sample(exact, uv + float2(i < 2 ? -1.0 : 1.0, i % 2 == 0 ? 0.6 : -0.6) * float2(0.0016, 0.0028)).rgb; if (a.z > 0.9) { map = a; kind = 4; n = a.x * 88.0 - 0.5; } }
    if (kind == 2 || kind == 4) {
        int k = int(floor(n)); float f = n - float(k); loud = mix(pianoRings(s, k), pianoRings(s, k + 1), f); if (still > 0.01) loud = mix(loud, pianoChord(round(n), u.time).y, still);
        // A string that sounds is a blur, widest in its middle: seen at both ends of its swing at once.
        if (kind == 4) { loud *= mix(0.30 + 0.85 * mix(pianoByte(downs, k, 255.0), pianoByte(downs, k + 1, 255.0), f), 1.0, still) * smoothstep(0.0, 0.22, map.y) * (1.0 - smoothstep(0.72, 1.0, map.y));
            if (loud > 0.02) { float2 aside = 0.0019 * loud * float2(0.62, 0.10) * (1.0 - 0.45 * map.y); float l = pic[4].sample(fine, from + aside, there).g, m = pic[4].sample(fine, from - aside, there).g; lines.y = 0.35 * lines.y + 0.45 * (l * l + m * m); } }
    }
    c *= c; up *= up; c = c * c / (c + 0.012); up = up * up / (up + 0.02);   // (black lacquer stays black)
    float3 sum = c.x * warm + c.y * cool + c.z * tail + up * in.above;
    if (kind == 4) {
        // They shine as loud as their note is; a kick runs down the copper ones.
        float run = 0.0; if (n < 20.0) for (int k = 0; k < 4; k++) { float4 e = s.hits[k]; if (e.x > 0.9) continue; float w = (map.y + 0.08 - e.x * 1.5) / 0.13; run = max(run, e.y * exp(-w * w) * (1.0 - e.x)); }
        float3 ink = album(stops, 2.9 + n * 0.022, 0.74); ink = ink / max(0.35, max(ink.x, max(ink.y, ink.z))); float lit = 0.10 + 1.2 * c.z + 0.8 * c.x + 0.5 * c.y;
        sum += (ink * 0.9 + 0.1) / max(tone, 0.45) * lines.y * lit * (2.6 * loud + 3.2 * run * (1.0 - still));
    } else if (kind == 2) sum *= 1.0 + lines.z * (2.4 * loud + 5.0 * in.hat * step(0.55, hash1(float2(round(n), 5.0))) * smoothstep(15.0, 50.0, n));
    return finish(mix(sum * tone, block.rgb / max(block.w, 0.001), block.w) * 1.45, in.position, u);
}

// MARK: - Ferris Wheel

// ----------------------------------------------------------- ferris wheel
// A large old wheel on a fairground in the rain, and all of it once more in the wet ground. (It stood on a closed one, by itself, until the owner, 27 Dec 2026:
// "ferris wheel has nothing happening in foreground background".) Behind it stalls are open under strings of bulbs, a carousel turns, and people cross the square.
// Each of its twenty-four spokes is a bar that fills from the hub outwards with the note of the place it stands at: low ones at the lower left, up over the
// top to the high ones at the lower right. The inner rings are the bass, the lamps in the cabins the voice; a kick lights the legs and the hub, hats single bulbs on the rim.
/// The music as a level, of which the gaps between the notes are part (measured against two songs: of the voice the loudest few of its bands say
/// most, their mean very little, and a band held against its own last second less than the band itself). 0...1, and less in a quiet passage.
static float ferLevel(S s, int from, int to, float hard, float low, float wide) { float v = 0.0, reach = 0.42 + 0.68 * s.info.z; for (int k = from; k < to; k++) v += pow(max(0.0, s.bands[k]), hard); v = pow(v / float(to - from), 1.0 / hard) / reach; return clamp((v - low) / wide, 0.0, 1.1) * mix(0.55, 1.0, smoothstep(0.05, 0.7, s.info.z)); }
static float ferBass(S s) { return ferLevel(s, 6, 19, 2.0, 0.40, 0.40); }
static float ferVoice(S s) { return ferLevel(s, 21, 45, 12.0, 0.54, 0.32); }
static float ferHats(S s) { return ferLevel(s, 56, 63, 6.0, 0.32, 0.45); }
/// One note's own: band `x` with its neighbours.
static float ferNote(S s, float x) { int k = int(clamp(x, 0.0, 1.0) * 60.0); return ferLevel(s, k, k + 4, 4.0, 0.36, 0.48); }
constant float ferF = 0.90, ferHorizon = -0.20, ferEye = 0.085, ferFar = 3.0, ferHigh = 1.13, ferTurn = 0.5235988, ferSide = 0.17 * 3.0 / 0.90;   // as in fair.py
constant int ferSpokes = 24, ferBulbs = 20;
struct FerView { float2 mid; float near; };
static FerView ferView(U u) { float shape = u.size.x / u.size.y; FerView v; v.near = clamp(shape / 2.30, 1.0, 1.42); v.mid = float2(0.17 * smoothstep(1.55, 0.70, shape), 0.104 * smoothstep(1.0, 1.42, v.near)); v.near *= mix(0.80, 1.0, smoothstep(0.55, 1.0, shape)); return v; }
/// From the wheel to the world: along it, up, and out of it towards you; and from there to the picture (its height is 1).
static float3 ferWorld(float along, float up, float over) { return float3(ferSide + along * cos(ferTurn) + over * sin(ferTurn), ferHigh + up, ferFar + along * sin(ferTurn) - over * cos(ferTurn)); }
static float3 ferOn(float a, float r, float over) { return ferWorld(r * cos(a), r * sin(a), over); }
static float2 ferSeen(float3 p) { return float2(ferF * p.x / p.z, ferHorizon + ferF * (p.y - ferEye) / p.z); }
static float4 ferPlace(float2 p, U u) { FerView v = ferView(u); p = (p - v.mid) * v.near; return float4(p.x * 2.0 * u.size.y / u.size.x, p.y * 2.0, 0.0, 1.0); }
static float2 ferAt(float2 p) { return float2(0.5 + p.x / 2.37037, 0.5 - p.y); }
static float2 ferPoint(float4 position, U u) { FerView v = ferView(u); return at2(position, u) / v.near + v.mid; }
/// The puddles: where on the picture one sees what this water shows at `p`. They are a hand deep and small, so their waves are a third as long as a lake's and low; the wind in them grows with the music.
/// (There was one sway to and fro for all of it, and thin rings laid over it as light, which left the mirrored wheel as it was; and then the whole fair stood in one lake.)
static float ferReach(S s) { return 0.014 * mix(0.40, 1.0, waterWind(s)); }   // no further than this from where it would be in still water
struct FerWet { float2 at; float rough, lean; };
template <int first = 6> static FerWet ferWater(float2 p, U u, S s, float reach) {
    float down = max(0.002, ferHorizon - p.y), close = ferEye * 20.0 / down, point = 1.0 / (tall(u) * ferView(u).near), wind = waterWind(s); float2 on = float2(p.x, ferF) * close, foot = float2(1.0, ferF / down) * close * point;
    Water w = water<first>(on * 3.0, foot * 3.0, 1.73 * u.time, 0.0006 + 0.0013 * wind, 0.0007 + 0.0022 * wind);
    FerWet o; o.lean = w.lean.y; o.at = float2(p.x + 2.0 * down * w.lean.x, ferHorizon - abs(down + clamp(1.8 * w.lean.y, -reach, reach))); o.rough = min(reach * 0.5, 1.8 * sqrt(w.fine)); return o;
}
constexpr sampler ferPic(filter::linear, mip_filter::linear, address::clamp_to_edge);
/// The ground at `p`: how clearly it mirrors (x: all of it in a puddle, a little on the wet rim round one, nothing on asphalt), how much of the light bare asphalt throws back there (y),
/// how much of what stands there is hidden by something before it (z), and how freely the water moves (w: not at all at its edge, where it is a film).
static float4 ferGround(float2 p, texture2d<float> ground, thread float &on) { float2 at = ferAt(p), f = fract(at * float2(ground.get_width(), ground.get_height()) - 0.5); float3 g = ground.sample(ferPic, at).rgb; on = 0.0; if (p.y > ferHorizon + 0.004) return float4(0.0, 0.0, g.b, 0.0); on = 1.0; if (p.y > -0.245) { float4 seen = step(0.06, ground.gather(ferPic, at, int2(0), component::y)); float share = dot(seen, float4((1.0 - f.x) * f.y, f.x * f.y, f.x * (1.0 - f.y), (1.0 - f.x) * (1.0 - f.y))); on = smoothstep(0.35, 0.65, share); g.g /= max(share, 0.01); } float deep = g.r, pool = smoothstep(0.47, 0.56, deep), wet = pool + (1.0 - pool) * 0.22 * smoothstep(0.30, 0.47, deep); return float4(on * wet, on * (1.0 - wet) * (0.10 + 1.95 * saturate(g.g - 0.12)), g.b, smoothstep(0.50, 0.64, deep)); }
static float4 ferGround(float2 p, texture2d<float> ground) { float on; return ferGround(p, ground, on); }
/// Its grain: the stones in the asphalt, each size of them as far away as one can still see it.
static float ferGrain(float2 p, U u) {
    float down = max(0.002, ferHorizon - p.y), close = ferEye * 20.0 / down; float2 on = float2(p.x, ferF) * close; float foot = ferF / down * close / (tall(u) * ferView(u).near), size = log2(max(foot * 1.5, 0.011)), k = floor(size), f = size - k, one = exp2(-k);
    float a = noise1(on * one), b = noise1(on * one * 0.5 + 31.7), c = noise1(on * one * 0.25 + 7.3); a = mix(a, b, f); b = mix(b, c, f); a = 0.62 * a + 0.38 * b; return mix(1.0, 0.30 + 2.6 * a * a, mix(1.0, 0.30, smoothstep(0.03, 0.45, foot)));
}
static float ferAngle(U u) { return u.flow * 0.042; }
/// How far a spoke at angle `a` is lit (0 at the hub, 1 at the rim).
static float ferBar(float a, S s) { float x = fract((-1.5707963 - a) / 6.2831853); x = 0.03 + 0.80 * x; float v = ferNote(s, x); v = 0.07 + 0.95 * v * (0.35 + 0.65 * v); 
    // With nothing playing it runs a slow programme of its own: they fill and empty again, one side a little after the other.
    float t = s.info.w; return mix(v, 0.10 + 0.88 * smoothstep(-0.75, 0.85, sin(t * 0.62 + 0.55 * sin(a + t * 0.11))), s.state.y); }
static float ferKick(S s) { float g = 0.0; for (int k = 0; k < 2; k++) if (s.hits[k].y > 0.0) g = max(g, s.hits[k].y * exp(-s.hits[k].x * 5.6)); return g; }
static float ferSnare(S s) { float g = 0.0; for (int k = 8; k < 10; k++) if (s.hits[k].y > 0.0) g = max(g, s.hits[k].y * exp(-s.hits[k].x * 6.0)); return g; }
struct FerLamps { float3 rim, ring, cabin, leg; };
static FerLamps ferLamps(Stops stops, S s) { FerLamps l; l.rim = album(stops, 1.0, 0.84) * (0.42 + 0.35 * s.info.z + 0.30 * s.pad); l.ring = album(stops, 2.0, 0.74) * (0.10 + 1.15 * ferBass(s) + 0.45 * s.state.y * smoothstep(-0.2, 0.9, sin(s.info.w * 0.62 + 2.2))); l.cabin = mix(album(stops, 1.0, 0.90), float3(1.0, 0.80, 0.55), 0.45) * (0.16 + 1.25 * ferVoice(s) + 0.55 * s.state.y * smoothstep(-0.3, 0.9, sin(s.info.w * 0.41 + 1.0))); l.leg = album(stops, 4.0, 0.76) * (0.12 + 1.6 * ferKick(s)); return l; }
/// How bright the bulbs on the wires are at `x`: never out, and brighter with the note that belongs there.
static float ferWire(float x, U u, S s) { float at = clamp(0.5 + x / 1.8, 0.0, 1.0), v = ferNote(s, 0.05 + 0.78 * at); return mix(0.60 + 1.15 * v * v, 0.80 + 0.38 * sin(u.time * 0.9 - at * 9.0), s.state.y); }
/// The carousel's own lamps: with the tune.
static float3 ferTurnLamp(U u, Stops stops, S s) { return mix(vivid(album(stops, 1.4, 0.80)), float3(1.0, 0.66, 0.32), 0.62) * mix(0.78 + 0.75 * ferVoice(s), 0.98, s.state.y); }
/// The colours of what is lit behind, and how much: the stalls are lamps and stay about as they are, warmer here and paler there; the rides are the cover's, one kind goes with a middle note and the other with the bass; the bulbs on the wires play from left to right.
struct FerFair { float3 stall, first, second, wire, turn; };
static FerFair ferFair(float2 p, U u, Stops stops, S s) {
    FerFair f; float t = u.time, here = noise1(float2(p.x * 5.3 + 2.0, 6.0)); f.stall = mix(mix(float3(1.0, 0.21, 0.0), float3(1.0, 0.34, 0.05), here), vivid(album(stops, 1.0 + 2.0 * here, 0.76)), 0.10) * (0.62 + 0.55 * here + 0.30 * s.pad + 0.05 * sin(t * 1.3 + p.x * 9.0));
    f.first = vivid(album(stops, 2.6, 0.76)) * mix(0.55 + 1.05 * ferNote(s, 0.56), 0.80 + 0.25 * sin(t * 0.50), s.state.y) * (0.82 + 0.30 * sin(p.y * 150.0 - t * 3.1)); f.second = vivid(album(stops, 0.6, 0.76)) * mix(0.55 + 1.00 * ferBass(s), 0.80 + 0.25 * sin(t * 0.41 + 2.0), s.state.y);
    f.wire = mix(vivid(album(stops, 2.0 + 2.4 * p.x, 0.80)), float3(1.0, 0.29, 0.04), 0.66) * ferWire(p.x, u, s) * (0.70 + 0.55 * noise1(float2(p.x * 21.0, 2.0))); f.turn = ferTurnLamp(u, stops, s); return f;
}
fragment half4 wlFerrisBackground(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> fair [[texture(0)]], texture2d<float> ground [[texture(1)]], texture2d<float> life [[texture(4)]], texture2d<float> more [[texture(6)]]) {
    float2 p = ferPoint(in.position, u), a = ferAt(p); float lit = 0.0, on = 0.0; float4 g = 0.0; if (p.y < ferHorizon) { g = ferGround(p, ground, on); if (g.x * g.w > 0.02) { FerWet w = ferWater(p, u, s, 0.03); a = ferAt(p + (w.at - p) * g.w); lit = g.x * g.w * smoothstep(0.006, 0.030, abs(w.lean)); } } float3 v = fair.sample(ferPic, a).rgb; v *= v; FerLamps l = ferLamps(stops, s); float high = abs(p.y - ferHorizon);
    float3 dusk = mix(album(stops, 0.0, 0.62), album(stops, 3.0, 0.36), smoothstep(0.0, 0.34, high)); dusk = quiet(dusk, 0.62);
    // What all the spokes together throw on the place, and what the rings, the cabins and the legs do.
    float all = 0.0; for (int k = 0; k < 12; k++) all += ferBar(float(k) * 0.5235988 + 0.26, s) / 12.0; float3 wheel = quiet(l.rim * 0.30 + l.ring * 0.22 + l.cabin * 0.22 + album(stops, 0.5, 0.74) * 0.55 * all, 0.75);
    float3 c = dusk * v.r * (0.030 + 0.13 * v.r) * (0.55 + 0.9 * noise1(float2(p.x * 1.5 - u.flow * 0.10, p.y * 5.0 + 0.3 * sin(p.x * 2.0)))) + wheel * v.g * (0.018 + 0.085 * v.g) + quiet(l.leg, 0.8) * v.b * (0.02 + 0.11 * v.b);
    c += (dusk * 0.13 + wheel * 0.16) * lit;   // the slopes of the ripples catch the lit air over the place
    // What is lit behind, each kind in its own colour, with what it throws round it.
    float3 q = life.sample(ferPic, a).rgb; float2 m = more.sample(ferPic, a).rg; q *= q; m *= m; if (max(max(q.r, q.g), max(q.b, max(m.r, m.g))) > 0.0004) { FerFair f = ferFair(p, u, stops, s);
        c += f.stall * q.r * (0.42 + 1.05 * q.r) + f.first * q.g * (0.40 + 1.30 * q.g) + f.second * q.b * (0.62 + 0.95 * q.b) + f.wire * m.r * (0.12 + 2.1 * m.r * m.r) + f.turn * m.g * (0.05 + 0.10 * m.g); }
    // Bare asphalt: dark, and every light on it broken up by its stones.
    if (g.y > 0.0) c = mix(c, c * g.y / max(1.0 - g.x, 0.1) * ferGrain(p, u), saturate(1.0 - g.x) * on);
    return finish(c, in.position, u);
}
// Its steel: spokes, rims and rings on either side, the ties between them, and the legs.
struct FerSteel { float4 position [[position]]; float2 q; float3 ink; float2 over [[flat]]; float under [[flat]]; };   // `over`: what a step across the picture is, in its own width
static FerSteel ferSteel(uint v, int n, bool front, bool under, U u, Stops stops, S s) {
    if (front && n >= 480) n = n < 504 ? n + 24 : n < 528 ? n - 24 : n;   // (the hub first, then the legs before it, then the bearings on those)
    float A = ferAngle(u), side = front ? 0.075 : -0.075, wide = 0.0040, plain = 1.0, light = 0.0, light2 = 0.0; float3 a, b; FerLamps l = ferLamps(stops, s); float3 ink = 0.0, ink2 = 0.0; const float part = 6.2831853 / float(ferSpokes);
    if (n < 240) { int k = n % 24; float c = A + float(k) * part, bar = ferBar(c, s); float r0 = 0.07, r1 = 0.995, o0 = 0.0, o1 = 0.0; if (n < 48) { o0 = o1 = n < 24 ? 0.013 : -0.013; o0 *= 0.7; } else { int j = (n - 48) / 24; r0 = 0.125 + 0.105 * float(j); r1 = r0 + 0.026; o0 = (j & 1) ? 0.013 : -0.013; o1 = -o0; wide = 0.0020; }
        float2 d = float2(cos(c), sin(c)), e = float2(-d.y, d.x); float2 p = d * r0 + e * o0, q = d * r1 + e * o1; a = ferWorld(p.x, p.y, side); b = ferWorld(q.x, q.y, side); light = smoothstep(0.10, -0.03, (r0 - 0.10) / 0.80 - bar) ; light2 = smoothstep(0.10, -0.03, (r1 - 0.10) / 0.80 - bar);
        float3 own = album(stops, float(k % 3) * 1.0 + 0.2, 0.70); ink = own * light * 0.55 + l.ring * 0.10; ink2 = own * light2 * 0.55 + l.rim * 0.12; }
    else if (n < 480) { int k = (n - 240) % 48; float c = A + float(k) * part * 0.5, r0 = 1.0, r1 = 1.0; float c1 = c + part * 0.5; if (n >= 288 && n < 336) r0 = r1 = 0.925; if (n >= 336 && n < 432) { k = (n - 336); c = A + float(k) * part * 0.25; c1 = c + part * 0.25; r0 = (k & 1) ? 1.0 : 0.925; r1 = (k & 1) ? 0.925 : 1.0; wide = 0.0018; } if (n >= 432) { r0 = r1 = 0.50; wide = 0.0030; }
        a = ferOn(c, r0, side); b = ferOn(c1, r1, side); ink = ink2 = n < 432 ? l.rim * 0.30 + l.cabin * 0.05 : l.ring * 0.42; }
    else if (n < 504) { int k = n - 480, leg = k / 12, j = k % 12; float x = leg ? 1.0 : -1.0, o = front ? 1.0 : -1.0; float3 foot = ferWorld(x * 0.48, -ferHigh + 0.045, o * 0.23), top = ferWorld(0.0, 0.0, o * 0.105); float3 across = ferWorld(1.0, 0.0, 0.0) - ferWorld(0.0, 0.0, 0.0); float t0 = 0.0, t1 = 1.0, w0 = 1.0, w1 = 1.0; if (j < 2) { w0 = w1 = j ? 1.0 : -1.0; wide = 0.0125; } else { t0 = float(j - 2) / 10.0; t1 = t0 + 0.1; w0 = (j & 1) ? 1.0 : -1.0; w1 = -w0; wide = 0.0038; }
        a = mix(foot, top, t0) + across * w0 * mix(0.034, 0.012, t0); b = mix(foot, top, t1) + across * w1 * mix(0.034, 0.012, t1); ink = l.leg * 0.36 + l.rim * 0.13; ink2 = l.leg * 0.44 + l.rim * 0.08 + l.ring * 0.12; }
    else { int k = (n - 504) % 24; float c = A + float(k) * part, r = n < 528 ? 1.0 : 0.925; if (front) { bool cap = n >= 528; int h = k % 12; if (cap && k >= 12) { a = b = float3(0, 0, -1); } else { float t = float(h) * 0.2617994 + (cap ? 0.0 : A), big = cap ? 0.026 : 0.068, o = cap ? 0.120 : 0.090; a = ferOn(t, big, o); b = ferOn(t + 3.1415927, big, o); } } else { a = ferOn(c, r, -0.075); b = ferOn(c, r, 0.075); } wide = 0.0030; ink = ink2 = l.rim * 0.22 + l.cabin * 0.10; if (front) { bool cap = n >= 528; float t = float(k % 12) * 0.2617994 + (cap ? 0.0 : A); wide = cap ? 0.0036 : 0.0092; plain = 0.32; ink = (l.leg * 0.20 + l.ring * 0.10 + l.rim * 0.05) * (cap ? 1.25 : 0.55) * (0.75 + 0.25 * sin(t)); ink2 = ink * (0.75 - 0.25 * sin(t)) / (0.75 + 0.25 * sin(t)); } }
    if (under) { a.y = -a.y; b.y = -b.y; } if (!front) { ink *= 0.55; ink2 *= 0.55; }
    ink += album(stops, 3.0, 0.34) * 0.012; ink2 += album(stops, 3.0, 0.34) * 0.012;
    FerSteel o; o.under = under ? 1.0 : 0.0; o.q = 0; o.ink = 0; o.over = 0; o.position = float4(-9, -9, 0, 1); if (a.z < 0.0) return o; float2 p = ferSeen(a), q = ferSeen(b), d = normalize(q - p), e = float2(-d.y, d.x); bool end = v == 1 || v == 2 || v == 4, over = v == 2 || v == 4 || v == 5; float w = wide * ferF / (end ? b.z : a.z), least = 0.75 / tall(u), thin = min(1.0, w / least); w = max(w, least) * 1.25;
    if (under) { float still = mix(1.0, 0.45, waterWind(s)); ink *= still; ink2 *= still; }
    float wider = under ? 1.0 + ferReach(s) * (abs(e.y) + 0.3 * abs(e.x)) / w : 1.0; float2 at = (end ? q : p) + e * w * wider * (over ? 1.0 : -1.0); o.over = e * 1.25 / w; o.position = ferPlace(at, u); o.q = float2((over ? 1.25 : -1.25) * wider * plain, thin); o.ink = (end ? ink2 : ink); return o;
}
vertex FerSteel wlFerrisSteelBack(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) { return ferSteel(v, int(n), false, false, u, stops, s); }
vertex FerSteel wlFerrisSteelFront(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) { return ferSteel(v, int(n), true, false, u, stops, s); }
vertex FerSteel wlFerrisSteelUnder(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) { return ferSteel(v, int(n % 552), n >= 552, true, u, stops, s); }
fragment half4 wlFerrisSteelFragment(FerSteel in [[stage_in]], U u [[buffer(0)]], S s [[buffer(3)]], texture2d<float> ground [[texture(1)]]) {
    float2 p = ferPoint(in.position, u); float4 g = ferGround(p, ground); if (in.under > 0.5) { if (g.x < 0.02) discard_fragment(); FerWet w = ferWater<8>(p, u, s, ferReach(s)); in.q.x += dot(w.at - p, in.over) * g.w; float soft = 1.0 + 0.7 * w.rough * abs(in.over.y); in.q.x /= soft; in.q.y /= soft; if (abs(in.q.x) > 1.25) discard_fragment(); }
    float a = smoothstep(1.25, 0.80, abs(in.q.x)) * in.q.y, round = sqrt(max(0.0, 1.0 - 0.8 * in.q.x * in.q.x)); a *= in.under > 0.5 ? g.x * 0.75 : 1.0 - g.z;
    half4 o = finish(in.ink * (0.35 + 0.85 * round), in.position, u); return half4(o.rgb * half(a), half(a * (in.under > 0.5 ? 0.6 : 1.0)));
}
// The cabins, that hang upright whatever the wheel does.
struct FerCabin { float4 position [[position]]; float2 uv; float frame [[flat]], under [[flat]]; float3 paint [[flat]]; int n [[flat]]; };
static FerCabin ferCabin(uint v, int n, bool under, U u, Stops stops) {
    // (The far side of the wheel first.)
    int k = n; float a = ferAngle(u) + (float(k) + 0.5) * 6.2831853 / 24.0; float3 hang = ferOn(a, 0.9625, 0.0); const float size = 0.128; float sway = 0.05 * sin(u.flow * 0.9 + float(k) * 1.9); float2 c = float2(v == 1 || v == 2 || v == 4 ? 0.5 : -0.5, v == 2 || v == 4 || v == 5 ? 0.5 : -0.5) * 1.62, d = turn2(c - float2(0.0, 0.68), sway) * size; float2 at;
    FerCabin o; o.frame = clamp(atan((hang.y - ferEye) / hang.z) / 0.31416, 0.0, 1.999); o.under = under ? 1.0 : 0.0; if (under) { at = ferSeen(float3(hang.x, -(hang.y + d.y), hang.z)) ; at.x += d.x * ferF / hang.z; o.frame = 0.0; } else at = ferSeen(hang) + d * ferF / hang.z;
    o.position = ferPlace(at, u); o.uv = float2(c.x / 1.62 + 0.5, 0.5 - c.y / 1.62); o.paint = album(stops, float((k * 2) % 5) + 0.1, 0.56); o.n = k; return o;
}
vertex FerCabin wlFerrisCabin(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]]) { return ferCabin(v, int(n), false, u, stops); }
vertex FerCabin wlFerrisCabinUnder(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]]) { return ferCabin(v, int(n), true, u, stops); }
fragment half4 wlFerrisCabinFragment(FerCabin in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> ground [[texture(1)]], texture2d<float> light [[texture(2)]], texture2d<float> mask [[texture(3)]]) {
    float2 p = ferPoint(in.position, u); float4 g = ferGround(p, ground); if (in.under > 0.5) { if (g.x < 0.02) discard_fragment(); in.uv += (ferWater(p, u, s, ferReach(s)).at - p) * g.w * (ferFar / (0.128 * 1.62 * ferF)); if (any(in.uv != saturate(in.uv))) discard_fragment(); }
    float f = floor(in.frame), m = smoothstep(0.35, 0.65, in.frame - f); float2 a = float2((clamp(in.uv.x, 0.01, 0.99) + f) / 3.0, in.uv.y), b = a + float2(1.0 / 3.0, 0.0); float3 v = mix(light.sample(ferPic, a).rgb, light.sample(ferPic, b).rgb, m); float2 k = mix(mask.sample(ferPic, a).rg, mask.sample(ferPic, b).rg, m); v *= v; float cover = k.x; if (cover < 0.01) discard_fragment();
    FerLamps l = ferLamps(stops, s); float dead = in.n == 7 || in.n == 18 ? 0.0 : 0.7 + 0.5 * hash1(float2(float(in.n), 4.0)); float3 paint = mix(float3(0.55), in.paint * 1.3, k.y / max(k.x, 0.05)); float3 c = paint * (l.cabin * dead * v.r * 1.5 + (l.rim * 0.36 + l.ring * 0.05) * v.g + album(stops, 3.0, 0.4) * v.b * 0.02);
    cover *= in.under > 0.5 ? g.x * 0.75 : 1.0 - g.z; half4 o = finish(c, in.position, u); return half4(o.rgb * half(cover), half(cover));
}
// The bulbs. `where`: on which part, and how far along it.
struct FerBulb { float3 at, ink; float size; };
static FerBulb ferBulb(int n, bool front, U u, Stops stops, S s) {
    float A = ferAngle(u), side = front ? 0.088 : -0.088; const float part = 6.2831853 / 24.0; FerBulb b; FerLamps l = ferLamps(stops, s); float own = hash1(float2(float(n) * 1.37, front ? 2.0 : 9.0)), lit_ = 0.0; b.size = 0.0050; float3 ink = 0.0;
    if (n < 480) { int k = n % 24, j = n / 24; float c = A + float(k) * part, r = 0.10 + 0.80 * float(j) / 19.0, bar = ferBar(c, s); b.at = ferOn(c, r, side); lit_ = smoothstep(0.045, -0.03, float(j) / 19.0 - bar); lit_ *= 0.75 + 0.9 * smoothstep(-0.22, 0.0, float(j) / 19.0 - bar); ink = album(stops, float(k % 3) + 0.2, 0.70) * 1.25; }
    else if (n < 720) { int k = n - 480; b.at = ferOn(A + float(k) * part * 0.1, 1.012, side); lit_ = 1.0 + 3.2 * glint(s, own, 0.10) + 1.4 * ferHats(s) * smoothstep(0.55, 0.60, fract(own * 5.0)); ink = l.rim * 0.95; b.size = 0.0052; }
    else if (n < 864) { int k = n - 720; b.at = ferOn(A + (float(k) + 0.5) * part / 6.0, 0.925, side); lit_ = 1.0; ink = l.ring; }
    else if (n < 908) { int k = n - 864, leg = k / 22; float t = (float(k % 22) + 0.5) / 22.0; float o = front ? 1.0 : -1.0; b.at = mix(ferWorld((leg ? 1.0 : -1.0) * 0.48, -ferHigh + 0.05, o * 0.245), ferWorld(0.0, 0.0, o * 0.118), t); lit_ = 1.0; ink = l.leg * 1.05; b.size = 0.0060; }
    else if (n < 1004) { int k = n - 908; b.at = ferOn(A + (float(k) + 0.5) * part / 4.0, 0.50, side); lit_ = 1.0; ink = l.ring * 1.1; }
    else { int k = n - 1004; b.at = ferOn(A * 1.0 + float(k) * part, 0.060, side + 0.02); lit_ = 1.0; ink = l.leg * 1.2; b.size = 0.0068; }
    // No two alike: some burn low, one in fifteen is dead, one or two have a loose contact.
    float worth = own < 0.066 ? 0.0 : 0.28 + 1.05 * fract(own * 17.0) * fract(own * 17.0) + 0.25 * fract(own * 43.0); if (own > 0.985) worth *= step(0.35, noise1(float2(u.time * 5.0, own * 900.0))); b.size *= 0.86 + 0.28 * fract(own * 29.0); b.ink = ink * lit_ * worth * (front ? 1.0 : 0.42); return b;
}
struct FerBulbOut { float4 position [[position]]; float2 q; float3 ink [[flat]]; float under [[flat]], size [[flat]]; };
static FerBulbOut ferBulbOut(uint v, FerBulb b, bool under, U u, float reach = 0.0) {
    FerBulbOut o; o.under = under ? 1.0 : 0.0; o.q = 0; o.size = 1.0; o.ink = b.ink; o.position = float4(-9, -9, 0, 1); if (under) b.at.y = -b.at.y; float2 p = ferSeen(b.at), c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : -1.0); float r = b.size * ferF / b.at.z, least = 0.95 / tall(u); float dim = min(1.0, r / least); r = max(r, least); o.ink *= dim * dim; o.size = r; float2 far = under ? float2(3.6, 3.2 + reach / r) : float2(5.5);
    o.q = c * far; o.position = ferPlace(p + c * far * r, u); return o;
}
vertex FerBulbOut wlFerrisBulbBack(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) { return ferBulbOut(v, ferBulb(int(n), false, u, stops, s), false, u); }
vertex FerBulbOut wlFerrisBulbFront(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) { return ferBulbOut(v, ferBulb(int(n), true, u, stops, s), false, u); }
vertex FerBulbOut wlFerrisBulbUnder(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) { return ferBulbOut(v, ferBulb(n < 1028 ? int(n) : int(n) - 1028, n < 1028, u, stops, s), true, u, ferReach(s)); }
fragment half4 wlFerrisBulbFragment(FerBulbOut in [[stage_in]], U u [[buffer(0)]], S s [[buffer(3)]], texture2d<float> ground [[texture(1)]]) {
    float2 p = ferPoint(in.position, u); float4 g = ferGround(p, ground); float thin = 1.0;
    // In the water each is torn into short dashes, and where the ripples are too fine to see, drawn out downwards.
    if (in.under > 0.5) { if (g.x < 0.02) discard_fragment(); FerWet w = ferWater(p, u, s, ferReach(s)); in.q += (w.at - p) * g.w / in.size; thin = 1.0 / (1.0 + 0.8 * w.rough / in.size); in.q.y *= thin; if (dot(in.q, in.q) > 10.0) discard_fragment(); thin = sqrt(thin); }
    // A small bright glass, and what an eye or a lens makes of anything so bright in the dark.
    float r = length(in.q), core = smoothstep(1.35, 0.65, r), veil = 0.050 / (1.0 + 1.3 * r * r) * smoothstep(5.5, 2.5, r); float all = max(in.ink.r, max(in.ink.g, in.ink.b)); float3 deep = mix(in.ink, vivid(in.ink), 0.65); float3 c = mix(deep, float3(all), 0.55 * smoothstep(0.95, 0.15, r)) * core * 1.75 + deep * veil; float glass = 0.012 * core;
    c = (c + glass) * (in.under > 0.5 ? g.x * 0.62 * thin : 1.0 - g.z); half4 o = finish(c, in.position, u); return half4(o.rgb, 0.0h);
}
/// On wet asphalt each lamp is drawn out into a long upright streak.
struct FerStreak { float4 position [[position]]; float2 q; float3 ink [[flat]]; };
vertex FerStreak wlFerrisStreak(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    int k = int(n) < 24 ? -1 : (int(n) - 24) * 1028 / 396; FerBulb b; if (k >= 0) { b = ferBulb(min(k, 1027), true, u, stops, s); b.ink *= 2.6; } else { FerLamps l = ferLamps(stops, s); b.at = ferOn(ferAngle(u) + (float(n) + 0.5) * 6.2831853 / 24.0, 0.93, 0.0); b.ink = l.cabin * 5.0; }
    b.at.y = -b.at.y; float2 p = ferSeen(b.at), c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : -1.0); FerStreak o; o.q = c; o.ink = b.ink; float own = hash1(float2(float(n), 5.0)), more = hash1(float2(float(n), 23.0)); o.ink *= 0.35 + 1.5 * own * own; o.position = ferPlace(p + c * float2(0.0075 + 0.0085 * more, 0.060 + 0.055 * own), u); return o;
}
fragment half4 wlFerrisStreakFragment(FerStreak in [[stage_in]], U u [[buffer(0)]], texture2d<float> ground [[texture(1)]]) {
    float a = exp(-in.q.x * in.q.x * 4.5 - in.q.y * in.q.y * 3.2) * smoothstep(1.0, 0.8, abs(in.q.y)) * smoothstep(1.0, 0.7, abs(in.q.x)); if (a < 0.012) discard_fragment(); float2 p = ferPoint(in.position, u); float4 g = ferGround(p, ground); if (g.y < 0.01) discard_fragment(); float grain = ferGrain(p, u);
    half4 o = finish(mix(in.ink, vivid(in.ink), 0.6) * a * g.y * grain * 0.036, in.position, u); return half4(o.rgb, 0.0h);
}
// The carousel, as it turns: a sixth of a turn in thirty-two pictures, after which it is the same again.
struct FerTurn { float4 position [[position]]; float2 uv; float2 frame [[flat]]; float under [[flat]], mixed [[flat]]; float3 own [[flat]], wheel [[flat]]; };
constant float3 ferTurns = float3(-1.55, 0.0, 3.25);   // where it stands
vertex FerTurn wlFerrisCarousel(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    const float size = 0.40 / 1.12; float2 c = float2(v == 1 || v == 2 || v == 4 ? 0.5 : -0.5, v == 2 || v == 4 || v == 5 ? 1.0 : 0.0); bool under = n == 0; float3 at = ferTurns + float3(c.x * 2.60 * size, (under ? -1.0 : 1.0) * c.y * 1.60 * size, 0.0); float2 p = ferSeen(at);
    float step_ = fract(u.time / 2.9) * 32.0; FerTurn o; o.position = ferPlace(p, u); o.uv = float2(c.x + 0.5, 1.0 - c.y); o.frame = float2(floor(step_), fmod(floor(step_) + 1.0, 32.0)); o.mixed = fract(step_); o.under = under ? 1.0 : 0.0; FerLamps l = ferLamps(stops, s); o.own = ferTurnLamp(u, stops, s); o.wheel = l.rim * 0.5 + l.ring * 0.3 + l.cabin * 0.2; return o;
}
fragment half4 wlFerrisCarouselFragment(FerTurn in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> ground [[texture(1)]], texture2d<float> pictures [[texture(5)]], texture2d<float> more [[texture(6)]]) {
    float2 p = ferPoint(in.position, u); float4 g = ferGround(p, ground); if (in.under > 0.5) { in.uv += (ferWater(p, u, s, ferReach(s)).at - p) * saturate(4.0 * g.x) * float2(1.0 / 2.60, 1.0 / 1.60) * (ferTurns.z / (0.40 / 1.12 * ferF)); if (any(in.uv != saturate(in.uv))) discard_fragment(); }
    // Between two pictures each thing is taken where it is on its way: the front goes to the right, the back to the left, the inner horses and the drum more slowly. Of these four ways the one is right in which both pictures, a little blurred, show the same.
    const float2 cell = float2(1.0 / 8.0, 1.0 / 4.0), first = float2(fmod(in.frame.x, 8.0), floor(in.frame.x / 8.0)), next = float2(fmod(in.frame.y, 8.0), floor(in.frame.y / 8.0)), less = float2(1.0, 768.0 / 1080.0); float x = (in.uv.x - 0.5) * 2.60, z = (1.0 - in.uv.y) * 1.60, over = smoothstep(0.30, 0.70, in.mixed), fine = pictures.calculate_clamped_lod(ferPic, in.uv * cell), dye = 0.0, all = 1e-6; float3 v = 0;
    const float4 out = float4(z > 1.32 ? 3.0 * max(0.0, 1.515 - z) : z > 1.19 ? mix(1.28, 0.585, (z - 1.19) / 0.13) : z > 1.02 ? 1.28 : 0.95, z > 0.88 ? -1.04 : -0.79, 0.59, abs(x) < 0.27 ? 0.27 : -0.53), liked = float4(0.06, 0.0, 0.03, 0.03); int ways = z > 1.10 || z < 0.12 ? 1 : 4;
    for (int k = 0; k < ways; k++) {
        float by = z < 0.12 ? 0.0 : sign(out[k]) * 0.0327 / 2.60 * sqrt(max(0.0, out[k] * out[k] - x * x)); float2 e = (clamp(in.uv - float2(by * in.mixed, 0.0), 0.006, 0.994) + first) * cell, f = (clamp(in.uv + float2(by * (1.0 - in.mixed), 0.0), 0.006, 0.994) + next) * cell; float3 a = pictures.sample(ferPic, e, level(fine + 1.3)).rgb, b = pictures.sample(ferPic, f, level(fine + 1.3)).rgb, d = abs(a - b);
        float good = 0.5 * min(a.g, b.g) - 1.6 * max(d.r, max(d.g, d.b)) + liked[k], part = exp(26.0 * good); all += part;
        v += part * mix(pictures.sample(ferPic, e, level(fine)).rgb, pictures.sample(ferPic, f, level(fine)).rgb, over); dye += part * mix(more.sample(ferPic, e * less, level(fine)).b, more.sample(ferPic, f * less, level(fine)).b, over);
    }
    v /= all; dye *= 2.0 / all; float cover = v.g; if (cover < 0.01) discard_fragment(); v *= v;
    float roof = smoothstep(0.46, 0.38, in.uv.y); float3 plain = mix(float3(0.9), album(stops, 0.6, 0.80), 0.35), dyed = mix(album(stops, 1.0, 0.70) * 1.5, album(stops, 2.4, 0.68) * 1.5, smoothstep(0.60, 0.90, dye)), paint = mix(plain, dyed, smoothstep(0.08, 0.42, dye)); float3 c = in.own * paint * v.r * (0.35 + 1.25 * v.r) * 1.25 + in.wheel * paint * v.b * mix(0.34, 0.40, roof) + album(stops, 3.0, 0.36) * 0.006;
    cover *= in.under > 0.5 ? g.x * 0.70 + 0.10 * g.y * ferGrain(p, u) : 1.0 - g.z; half4 o = finish(c, in.position, u); return half4(o.rgb * half(cover), half(cover));
}
/// What the lamps behind make of the wet air: mist that goes by slowly, in the colour of whatever is lit near it.
struct FerAir { float4 position [[position]]; };
vertex FerAir wlFerrisHaze(uint v [[vertex_id]], U u [[buffer(0)]]) { float2 c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : 0.0); FerAir o; o.position = ferPlace(float2(c.x * 1.7, mix(-0.235, 0.155, c.y)), u); return o; }
fragment half4 wlFerrisHazeFragment(FerAir in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> life [[texture(4)]], texture2d<float> more [[texture(6)]]) {
    float2 p = ferPoint(in.position, u); float t = u.time, up = p.y - ferHorizon; float2 q = float2(p.x * 2.6 - t * 0.030, p.y * 7.0 + 0.4 * sin(p.x * 2.1 + t * 0.06)); float a = layers<3>(q + 0.7 * noise1(q * 0.7 + float2(t * 0.03, 4.0))) * 1.06; float thick = smoothstep(0.26, 0.74, a) * smoothstep(-0.034, 0.020, up) * smoothstep(0.33, 0.04, up); if (thick < 0.004) discard_fragment();
    float2 at = ferAt(p + float2(0.0, -0.012)); float3 b = life.sample(ferPic, at, level(5.6)).rgb; float2 m = more.sample(ferPic, at, level(5.6)).rg; FerFair f = ferFair(p, u, stops, s); float3 c = f.stall * b.r + f.first * b.g + f.second * b.b + f.wire * m.r * 0.8 + f.turn * m.g * 0.35; c = quiet(c, 0.80) * 0.30 + quiet(album(stops, 3.0, 0.44), 0.5) * 0.016; half4 o = finish(c, in.position, u); return half4(o.rgb * half(thick), half(thick * 0.55));
}
// The rain: near the lights it shows in the air. (What it does to the puddles is `waterRain`: there were thin bright rings drawn on them.)
struct FerRain { float4 position [[position]]; float2 q; float much [[flat]]; float3 ink [[flat]]; };
vertex FerRain wlFerrisRain(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    float2 h = hash2(float2(float(n), 11.0)); float near = hash1(float2(float(n), 17.0)), fall = 1.1 + 1.3 * near, y = fract(h.y - u.time * fall / 1.3) * 1.3 - 0.62, lean = 0.085 + 0.030 * (hash1(float2(float(n), 29.0)) - 0.5), x = (h.x - 0.5) * 2.7 + lean * y; float2 c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : -1.0), d = normalize(float2(lean, 1.0)); float2 p = float2(x, y) + d * c.y * (0.007 + 0.022 * near * near) + float2(c.x * max(0.00045 + 0.0007 * near * near, 0.7 / tall(u)), 0.0);
    FerRain o; o.position = ferPlace(p, u); o.q = c; FerLamps l = ferLamps(stops, s); float lamp = exp(-pow(length((p - float2(0.17, 0.10)) * float2(1.0, 0.85)) * 1.9, 2.0)); o.ink = l.rim * lamp + mix(album(stops, 1.4, 0.8), float3(1.0, 0.8, 0.55), 0.5) * 0.35 * exp(-pow((p.y + 0.16) * 7.0, 2.0)); o.much = 0.034 + 0.095 * near * near; return o;
}
fragment half4 wlFerrisRainFragment(FerRain in [[stage_in]], U u [[buffer(0)]]) { float a = (1.0 - in.q.x * in.q.x) * smoothstep(1.0, 0.2, abs(in.q.y)) * in.much; half4 o = finish(in.ink * a, in.position, u); return half4(o.rgb, 0.0h); }


// MARK: - Promenade (27 Dec 2026)

// ================================================== Promenade, second version
// The same avenue and its pictures, 1.15 times closer. The trees and the houses lie in the dark now and are lit by the lanterns alone,
// brightest beside one and black a few metres off; those at the left are the bass, those at the right the voice, all the
// time. The strings of bulbs are the notes, low ones at the left; a kick runs away from you down them in 0.6 s. Bulbs are smaller, with a hot middle.
static float prom2Fresh(S s, float x) { float now = bandAt(s, x), low = now, high = now; for (int k = 0; k < 6; k++) { float v = heard(s, 0.15 + 0.16 * float(k), x); low = min(low, v); high = max(high, v); } return pow(clamp((now - low) / max(0.10, high - low), 0.0, 1.1), 1.6); }
/// How brightly the lanterns burn there.
static float prom2Lantern(S s, U u, float away, float side) {
    float own = noise1(float2(away * 2.3 + 5.0, side * 9.0 + 3.0)), low = heard(s, 0.10 * max(0.0, away - 1.0), 0.06);
    return mix(0.10 + mix(0.30 * lowNow(s) * lowNow(s) + 0.20 * (prom2Fresh(s, 0.07) + prom2Fresh(s, 0.13)) + 1.15 * s.kick, 1.15 * sungNow(s) * sungNow(s) + 0.26 * (prom2Fresh(s, 0.40) + prom2Fresh(s, 0.50) + prom2Fresh(s, 0.60)), side) + 0.0 * low, 0.78 + 0.26 * sin(u.time * (0.55 + 0.25 * own) - away * 1.1 + side), s.state.y) * mix(0.82, 1.16, own);
}
/// And a bulb, `away` down the avenue and `across` it (-1...1).
static float prom2Bulb(S s, U u, float away, float across, float own) {
    float ago = 0.19 * max(0.0, away - 1.2), x = 0.05 + 0.88 * (0.5 + 0.5 * clamp(across, -1.0, 1.0)), now = heard(s, ago, x), bed = 0.5 * (heard(s, ago + 0.20, x) + heard(s, ago + 0.45, x));
    float2 note = tune(s, ago); float sung = note.y * exp(-pow((0.5 + 0.5 * across - (0.25 + 0.55 * note.x)) * 6.5, 2.0));
    float v = 0.07 + 0.36 * crisp(now) + 3.4 * max(0.0, now - 0.93 * bed) + 0.8 * sung * (1.0 - s.state.y) + 1.6 * promKick(s, away) * smoothstep(0.35, -0.15, across);   // (a kick runs away from you down the strings, in 0.6 s)
    return mix(v, 0.80 + 0.42 * sin(u.time * (0.7 + 0.5 * own) - away * 1.6 + own * 7.0), s.state.y) * mix(0.80, 1.15, own);
}
fragment half4 wlPromenade2Background(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> dark [[texture(0)]], texture2d<float> light [[texture(1)]], texture2d<float> lamps [[texture(2)]]) {
    constexpr sampler whole(filter::nearest, address::clamp_to_edge);
    float2 p = at2(in.position, u); float wide = u.size.x / u.size.y, high = min(1245.0 / wide, 940.0), t = u.time, rest = s.state.y;
    float2 d = float2(p.x, -p.y) * high + float2(752.0, 542.0 + 20.0 * smoothstep(2.0, 3.5, wide)) - promEnd;
    // You stand in it, never quite still: what is near passes over what is far.
    float near = promNear(d); d -= min(near, 2.3) * float2(11.0 * sin(t * 0.21) + 4.0 * sin(t * 0.47 + 1.0), 2.4 * sin(t * 0.33)); d *= 1.0 - near * (0.011 + 0.011 * sin(t * 0.13));
    near = promNear(d); float away = 1.0 / near, up = max(0.0, -d.y), side = smoothstep(-90.0, 90.0, d.x); float2 at = d + promEnd;
    bool wet = d.y > 22.0 && d.y > 0.166 * abs(d.x) + 3.0;
    float lod = log2(max(1.0, high / (u.size.y * u.pixelScale.y) * 2560.0 / 1500.0));
    float3 c = 0.0; float among = 0.0;
    if (!wet) {
        // The trees sway a very little, more at their tips and in gusts that come down the avenue.
        float loose = smoothstep(60.0, 420.0, up) * smoothstep(0.110, 0.030, promGrey(promPhoto(dark, at, 5.0))), gust = 0.35 + 1.0 * noise1(float2(t * 0.35 - away * 0.5, side * 7.0)), turn = 6.0 * noise1(d * 0.008 + side * 9.0);
        float2 sway = float2(sin(t * 1.15 + turn) + 0.5 * sin(t * 2.3 + 2.0 * turn), 0.45 * sin(t * 0.95 + turn * 1.3)) * gust * (0.5 + near) * 3.0 * loose;
        // (The telephone that took it lifted its shadows: they go back down.)
        c = promPhoto(dark, at + sway, lod); { float v = promGrey(c); c *= v / (v + 0.007); }
        // What lights them: the lanterns, from beside the trunks, and the voice, up in the crowns.
        float low = smoothstep(330.0, 40.0, up) * smoothstep(8.0, 60.0, abs(d.x)), crown = smoothstep(70.0, 260.0, up), v = promGrey(c), lamp = prom2Lantern(s, u, max(1.0, away), side);
        float2 note = tune(s, 0.04); float sings = (0.30 * sungNow(s) + 0.95 * note.y * exp(-pow((log2(away) - 2.2 * note.x) * 1.1, 2.0))) * (1.0 - rest);
        float idle = rest * (0.16 + 0.22 * sin(t * 0.5 - away * 1.2 + side * 1.7));
        // (Each lantern stands 555 aside and burns 140 up, at whatever distance: how far a place is from the next one says how much of it falls there. The crowns and the roofs are out of its reach.)
        float2 off = float2(abs(d.x) * max(away, 0.55) - 555.0, up * max(away, 0.55) - 140.0) / float2(130.0, 100.0); off.x *= off.x > 0.0 ? 1.9 : 1.0; float falls = 1.0 / (1.0 + dot(off, off) * (1.0 + 0.5 * dot(off, off))); falls *= smoothstep(8.0, 60.0, abs(d.x));
        c *= 0.020 + 1.05 * falls * lamp * float3(1.20, 0.95, 0.62) + 0.010 * crown + 0.0 * low;
        c += mix(c * 1.2, v * 1.9 * vivid(album(stops, 0.30 * min(away, 3.6) + 0.8 * side + u.flow * 0.04, 0.70)), 0.58) * crown * smoothstep(0.002, 0.012, v) * (0.010 + 0.34 * sings + 0.22 * idle) * smoothstep(1.7, 0.5, up * max(away, 0.55) / 400.0);
    }
    bool any_ = up < 236.0;      // (Nothing hangs higher than that.)
    float4 who = any_ ? lamps.sample(whole, at / promSize) : float4(0.0); float depth = who.r * 255.0; bool last = depth > 254.5, head = depth > 253.5 && !last; float2 swing = 0.0;
    if (!wet && any_) { float z = depth * 0.0484; swing = float2(sin(t * 1.3 + z * 2.7) + 0.4 * sin(t * 2.9 + who.g * 9.0), 0.5 * sin(t * 1.9 + z * 4.0 + who.g * 5.0)) * (last || head ? 0.0 : 1.5 / max(1.0, z)); }
    float3 shine = any_ ? promPhoto(light, at + swing, lod) : float3(0.0);
    float2 g = float2(d.x / max(d.y, 1.0) * 1.586, 1717.0 / max(d.y, 1.0) * 0.01);      // the stone, in metres: across, and away
    if (wet) {
        c = promPhoto(dark, at, lod); float z = 101.0 / d.y, lamp = promKick(s, max(0.6, z)); float haze = heard(s, 0.19 * max(0.0, min(6.5, 222.0 / d.y) - 1.2), 0.05 + 0.88 * clamp(0.5 + d.x * 0.17 / d.y, 0.0, 1.0)); c *= 0.10 + 0.30 * haze * haze + 0.10 * lamp + 0.22 * rest;
        // The stone stays where it is; the light on it does not: a film of water lies on it, and the wind goes over that. (Half as long as a lake's waves are, and so quicker.)
        float point = high / tall(u), wind = waterWind(s); float2 on = float2(g.x, g.y * 100.0) * 2.2, foot = float2(3.49, 3777.0 / d.y) / d.y * point; float gust = noise1(on * float2(0.10, 0.035) + float2(-0.20, 0.32) * t);
        Water w = water(on, foot, 1.48 * t, 0.0016 + 0.0030 * wind, (0.0016 + 0.0085 * wind) * (0.35 + 1.3 * gust * gust));
        float2 by = float2(0.12 * d.y, 2170.0) * w.lean; float soft = 2.6; float3 here = promPhoto(light, at, soft + 0.4), there = promPhoto(light, at + by, soft);
        // (So the light is drawn out and torn while the joints and the grain of the stone keep their places.)
        shine *= clamp((there + 0.004) / (here + 0.004), 0.25, 2.6);
        among = smoothstep(0.05, 0.25, (here.r - here.b) / max(here.r, 1e-3));      // in a lantern's streak, whose middle is nearly white
        // A hat glints in the grain of it, here and there, in whatever light lies there.
        float2 cell = float2(g.x * 3.0, g.y * 100.0 * 1.7), of = floor(cell), in_ = cell - of - 0.5; float hat = glint(s, hash1(of), 0.22) * smoothstep(0.5, 0.15, length(in_)); if (hat > 0.01) { float3 sharp = promPhoto(light, at, lod); shine += max(0.0, sharp - here * 0.9) * hat * 5.0 + there * hat * 0.5; }
    }
    float v = max(shine.r, max(shine.g, shine.b));
    // (A bulb is a small thing with a hot middle: most of the glow round it goes.)
    if (!wet && !head) { float keep = 0.22 + 0.78 * smoothstep(0.10, 0.55, v); shine *= keep; v *= keep; }
    if (v > 0.0015) {
        // The yellow is the lanterns', wherever it is: theirs is the pair that stands over it.
        float yellow = !wet ? (head ? 1.0 : 0.0) : max(smoothstep(0.16, 0.50, (shine.r - shine.b) / max(shine.r, 1e-3)), among * smoothstep(0.35, 0.75, v)), pair = clamp(548.0 / max(60.0, abs(d.x)), 0.9, 6.5), a, b, own;
        float burn = prom2Lantern(s, u, pair, side); float3 warm = shine * burn; if (wet) warm.b = min(warm.b, 0.42 * warm.g);
        // (Down on the stone it is a calmer amber than the camera made it, and leans a little towards the album.)
        if (wet) { warm = max(0.0, mix(float3(promGrey(warm)), warm * float3(1.05, 0.84, 1.10), 0.70)) * 0.86; warm *= mix(float3(1.0), album(stops, floor(pair) * 1.3, 0.80) * 1.35, 0.42); }
        // (Turned down, a lantern goes to amber and never grey, and its glass stays the brightest thing about it.)
        if (head) { float glass = smoothstep(0.25, 0.75, v); warm = mix(warm, shine * (0.16 + 1.15 * burn), glass) * mix(float3(1.0, 0.66, 0.24), float3(1.0, 0.88, 0.60), saturate(burn * 0.75)); }
        // The white the bulbs', and each knows its own.
        float zone = wet ? clamp(222.0 / d.y, 0.9, 6.5) : clamp(170.0 / max(20.0, up), 1.2, 6.5); constexpr sampler soft(filter::linear, address::clamp_to_edge); float sure = wet && !last ? lamps.sample(soft, at / promSize).b : who.b, his = wet ? sure : step(0.5, sure); a = mix(zone, depth * 0.0484, his); b = mix(d.x * zone / 653.0, (who.g * 255.0 - 128.0) / 125.0, his); own = fract(depth * 0.3719 + who.g * 255.0 * 0.6180);
        float level = last ? mix(0.18 + 2.1 * sungNow(s), 0.85 + 0.25 * sin(t * 0.6 + who.g * 9.0), rest) : prom2Bulb(s, u, a, b, own); float core = wet ? 0.0 : smoothstep(0.30, 0.85, v); float3 cold = shine * (level * mix(0.15 + 0.85 * min(1.0, level), 1.0, wet ? 1.0 : 0.0) + core * (0.07 + 2.2 * level * level + 0.5 * level)); if (!wet && !last) cold *= mix(float3(1.10, 0.80, 0.50), float3(1.0), smoothstep(0.05, 0.75, level));      // (Turned down, a bulb goes warm.)
        if (!wet) cold *= smoothstep(0.0, 0.05, v); if (wet) cold *= mix(1.0, 0.42, smoothstep(70.0, 260.0, d.y)); float dyed = last ? 0.45 : step(own, 0.52) * 0.92; cold = promDye(cold, vivid(album(stops, own * 9.0 + 0.4, 0.74)), dyed * smoothstep(0.0, 0.8, sure), wet ? 0.0 : 0.80 * smoothstep(0.40, 0.85, v));
        c += mix(cold * 1.5, warm * 1.7, yellow);
    }
    // Now and then a leaf lets go: it comes down turning, lit by the lanterns it passes, lies on the stone for a while, and is gone.
    for (int k = 0; k < 7; k++) {
        float f = float(k), h = hash1(float2(f, 5.0)), beat = t / (12.0 + 7.0 * h) + h * 3.0, life = fract(beat); float2 o = hash2(float2(f + 3.0, floor(beat))); float q = hash1(float2(floor(beat), f + 11.0)), z = mix(0.52, 1.9, q * q), fall = min(1.0, life / 0.60);
        float over = 101.0 + mix(330.0, 540.0, o.y), high_ = over * (1.0 - fall), lies = smoothstep(0.985, 1.0, fall), x = (o.x < 0.5 ? -1.0 : 1.0) * mix(90.0, 430.0, fract(o.x * 2.0)) + (30.0 * sin(life * 21.0 + f) + 14.0 * sin(life * 47.0 + o.y * 9.0)) * (1.0 - lies);
        float size = mix(4.0, 6.4, o.y) / z; float2 e = d - float2(x, 101.0 - high_) / z, below = d - float2(x, 101.0 + high_) / z; if (abs(e.x) > size * 1.2) continue; bool shown = abs(e.y) < size * 1.2, mirrored = wet && high_ > 1.0 && abs(below.y) < size * 1.6; if (!shown && !mirrored) continue; if (!shown) e = below;
        float spin = (life * 40.0 * (0.6 + 0.6 * h)) * (1.0 - lies) + o.x * 6.0, tilt = mix(cos(life * 33.0 + f * 2.0), 0.24, lies); e = lies > 0.5 ? float2(e.x, e.y / 0.24) : turn2(e, 0.9 * sin(spin)); if (lies < 0.5) e.x /= max(0.16, abs(tilt)); e = turn2(e, spin * 0.35 + o.y * 5.0) / size;
        // (Five points, the middle one the longest, the edge never even, and folded along its middle.)
        float turn = atan2(e.x, e.y), five = turn * 0.95493, tip = 1.0 - abs(fract(five * 0.5 + 0.5) * 2.0 - 1.0), lobes = (0.36 + 0.64 * pow(tip, 1.3)) * (0.70 + 0.30 * cos(turn)) + 0.05 * sin(turn * 17.0 + f), px = 1.4 / (size * u.size.y * u.pixelScale.y / high), in_ = smoothstep(lobes + px, lobes - px, length(e)) * smoothstep(0.0, 0.02, life) * smoothstep(0.98, 0.80, life); if (in_ <= 0.0) continue;
        float3 leaf = mix(float3(0.17, 0.075, 0.022), float3(0.27, 0.15, 0.04), o.y) * (0.10 + 0.50 * prom2Lantern(s, u, max(1.0, z), x < 0.0 ? 0.0 : 1.0)) * (0.55 + 0.45 * tilt) * (e.x > 0.0 ? 1.25 : 0.70) * (0.75 + 0.5 * noise1(e * 5.0 + f));
        c = shown ? mix(c, leaf, in_) : c * (1.0 - 0.45 * in_); }
    return finish(c * 1.05, in.position, u);
}

// MARK: - Misty Lake (27 Dec 2026)

// ================================================== Misty Lake, second version
// The same village, lake and pictures, later: the cloud is dark but for one gap in it, low behind the ridge, where the last light
// comes through. The mist is brightest there and the lake carries a strip of it. The kick and the bass lift that gap and nothing
// else; the near shore is nearly black. The ridges behind have no line along their edge, and a lit window is a light in the mist.
static float mist2Fresh(S s, float x) { float now = bandAt(s, x), low = now, high = now; for (int k = 0; k < 5; k++) { float v = heard(s, 0.16 + 0.19 * float(k), x); low = min(low, v); high = max(high, v); } return pow(clamp((now - low) / max(0.10, high - low), 0.0, 1.1), 1.6); }
struct Mist2Sky { float3 one, two, three, inside, low; float swell, voice, drift, rest, gap; };
/// The cloud's own light at `uv` (x across, y down): two or three of the album's colours beside each other in the blue of the hour.
static float3 mist2Air(float2 uv, float heap, float side, Mist2Sky k, S s) {
    float x = uv.x + 0.28 * (side - 0.5), low = smoothstep(-0.10, 0.34, uv.y);
    float3 tone = mix(k.one, k.two, smoothstep(0.12, 0.62, x)); tone = mix(tone, k.three, smoothstep(0.55, 1.02, x + 0.25 * (0.4 - uv.y)));
    // (Two colours that meet would be grey between them.)
    tone = max(0.0, mix(float3(dot(tone, float3(0.25, 0.60, 0.15))), tone, 1.38));
    // (The last of the light lies low, over the hill; higher up the night is coming.)
    float light = mix(0.10, 0.62, low * low) * (0.10 + 1.20 * heap * heap);
    // One gap in the cloud, low behind the ridge at the right of the middle: there the last light comes through, and nowhere else.
    float2 g = (uv - float2(0.635, 0.262) - float2(0.10 * (side - 0.5), 0.05 * (heap - 0.5))) / float2(0.150, 0.062); g.y *= g.y < 0.0 ? 0.72 : 1.0; float hole = exp(-dot(g, g)) * smoothstep(0.02, 0.60, heap + 0.25), wide = exp(-dot(g, g) * 0.16); float2 d = (uv - float2(0.50, 0.25)) / float2(0.27, 0.115);
    float3 c = (tone * 1.25 * k.swell + k.low * 0.62) * light; float3 full = max(0.0, mix(float3(dot(tone, float3(0.25, 0.60, 0.15))), tone, 1.35)), hot = mix(full * 3.2, float3(1.0, 0.82, 0.66) * (0.30 + 1.4 * dot(tone, float3(0.33))), 0.16 + 0.26 * hole);
    c += hot * k.gap * (1.55 * hole + 0.24 * wide * (0.25 + 1.0 * heap));
    // (Its underside is lit from the village: each stretch of it by its own part of the sound, low at the left.)
    float part = clamp(uv.x * 0.90 + 0.04 + 0.35 * (side - 0.5), 0.0, 1.0), under = (uv.y - 0.275) / 0.105, loud = (bandAt(s, part) + heard(s, 0.05, part) + heard(s, 0.10, part)) / 3.0;
    c += (tone * 0.75 + float3(0.050, 0.026, 0.010)) * 0.80 * crisp(loud) * (1.0 - k.rest) * exp(-under * under) * (0.15 + 1.1 * heap);
    return c + k.inside * k.voice * exp(-dot(d, d)) * (0.20 + 0.8 * heap) * 0.75;
}
/// Thin mist at the foot of the trees and on the water, going the other way; `d` how far below the water's edge.
static float mist2Lies(float2 uv, float d, Mist2Sky k, texture2d<float> cloud) {
    float m = mistTile(cloud, float2(uv.x * mistWide * 0.80 + k.drift * 0.0330, 0.2 + (d < 0.0 ? d * 3.2 : 0.16 * log2(1.0 + d * 20.0))), 0.0);
    return 0.70 * smoothstep(0.42, 0.78, m) * (d < 0.0 ? exp(-d * d * 1500.0) : exp(-d * 9.0));
}
/// Two ridges far behind the hill, the further one the paler, each standing in fog of its own; cloud goes by before them, so
/// that only stretches of them show. `across` is a pixel, or how far it is blurred.
static float3 mist2Far(float2 uv, float3 air, float across, Mist2Sky k, texture2d<float> cloud) {
    for (int i = 0; i < 2; i++) {
        float x = uv.x * mistWide, top = i == 0 ? 0.150 + 0.105 * smoothstep(0.15, 1.25, x) - 0.055 * smoothstep(1.15, 1.75, x) : 0.290 - 0.120 * exp(-pow((x - 0.30) / 0.36, 2.0)) - 0.105 * exp(-pow((x - 1.62) / 0.42, 2.0));
        // (Its woods, as seen from there: crowns, no two alike, and now and then one that stands out.)
        if (uv.y < top - 0.03 || uv.y > top + 0.26) continue;
        float fine = i == 0 ? 1.7 : 1.0, crown = noise1(float2(x * 105.0 * fine, 5.0)), shape = 0.020 * (noise1(float2(x * 5.5, 9.0 + float(i))) - 0.5) + 0.0085 * (noise1(float2(x * 21.0, 3.0)) - 0.5);
        top += shape - (0.0026 * crown * crown + 0.0010 * noise1(float2(x * 260.0 * fine, 2.0))) / fine;
        float down = uv.y - top; if (down < -0.02 || down > 0.24) continue;
        float n = mistTile(cloud, float2(x, uv.y) * float2(0.46, 1.10) * (i == 0 ? 1.3 : 1.0) - float2(k.drift * (i == 0 ? 0.008 : 0.014), 0.0) + float2(0.31, 0.17) * float(i + 1), 0.0);
        float there = smoothstep(-across - 0.0022, across + 0.0030, down) * smoothstep(0.60, 0.34, n + 0.10 * noise1(float2(x * 3.0, 20.0))) * exp(-down * (i == 0 ? 13.0 : 9.0)) * mix(0.62, 1.0, smoothstep(0.0, 0.035, down));
        air = mix(air, air * 0.26 + k.low * 0.20, there * (i == 0 ? 0.40 : 0.66));
    }
    return air;
}
/// All that stands and drifts above the water, at `uv`; `soft` is how far it is blurred up and down (it is, in the water).
static float3 mist2Scene(float2 uv, float soft, U u, Stops stops, S s, Mist2Sky k, MIST) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(16)), whole(filter::nearest, address::clamp_to_edge);
    float2 q = float2(uv.x * mistWide, uv.y); float T = k.drift;
    // Two depths of cloud, the nearer finer and faster, and both sinking a little as they come over the hill.
    float a = mistTile(cloud, q * float2(0.42, 0.80) - float2(T * 0.0125, T * 0.0040), 0.0), a2 = mistTile(cloud, q * float2(0.42, 0.80) - float2(T * 0.0125 + 0.012, T * 0.0040 - 0.050), 1.0);
    float b = mistTile(cloud, q * float2(0.95, 1.75) - float2(T * 0.0360, T * 0.0105) + float2(0.37, 0.61), 0.0);
    float heap = clamp(0.5 + 1.25 * (0.42 * a + 0.58 * b - 0.5) + 1.7 * (a - a2), 0.02, 1.4), high = (mistShore - uv.y) / mistTall;
    float3 open = mist2Air(uv, heap, a, k, s), air = open; float across = max(1.6 / (u.size.y * u.pixelScale.y), 0.5 * soft);
    if (high > 1.0) return soft > 0.0 ? open : mist2Far(uv, open, across, k, cloud);
    float2 at = float2(uv.x, 1.0 - high), dx = float2(mistFit(u) / (mistWide * tall(u)), 0.0), dy = float2(0.0, max(dx.x * mistWide, soft) / mistTall); gradient2d fall(dx, dy);
    constexpr sampler even(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float far_ = depth.sample(even, at, fall).r, fog = far_ * far_ * 2.7;
    if (far_ > 0.985) return soft > 0.0 ? open : mist2Far(uv, open, across, k, cloud);
    // By day; then what is left of it at this hour: the red goes first, and white walls stay longest.
    float3 day = pow(hill.sample(fine, at, fall).rgb, float3(2.2)); float grey = dot(day, float3(0.18, 0.60, 0.22));
    float3 c = mix(float3(grey), day, 0.55) * (k.low * 1.75 + 0.16 * k.two * k.swell) * (0.62 + 0.40 * smoothstep(0.02, 0.45, grey)) * mix(0.16, 0.80, smoothstep(0.02, 0.42, far_));
    // The lamps: the rooms behind the glass, the sills and rails they fall on, and the lamps on the road's posts.
    float3 rooms = 0.0, lit = lamps.sample(fine, at, gradient2d(dx * 3.4, dy * 3.4)).rgb; lit *= lit; lit *= float3(1.25, 0.9, 0.9);
    if (lit.x + lit.y + lit.z > 0.0006) {
        float2 id = floor(owners.sample(whole, at).rg * 255.0 + 0.5); if (id.x > 0.5) {
            // (From a lamp behind an amber shade to a kitchen's white; what lights a room most is nearly white in a picture, its corners are amber.)
            float level_ = mistLight(id.x, id.y > 250.0, u, s, k.rest), tone = id.y / 200.0; float3 warm = mix(float3(1.0, 0.345, 0.060), float3(1.0, 0.585, 0.275), smoothstep(0.0, 0.75, tone)); warm = mix(warm, float3(1.0, 0.77, 0.52), smoothstep(0.80, 1.0, tone)); if (id.y > 250.0) warm = float3(0.50, 0.70, 1.0);
            // (A lamp is far brighter than a picture can show: in the water, drawn out, that comes to light.)
            rooms = warm * level_ * (lit.x * 2.8 * (1.0 + min(60.0 * soft, 2.0)) + (lit.y * 0.60 + lit.z * 0.9) * mix(float3(grey), day, 0.7));
        }
    }
    // Fog lies between the rows of houses and trees, each bank behind one row and before the next: thickest right over what
    // hides its foot, thin above that. They drift past each other, the near ones faster, and are never quite closed.
    float3 place = rows.sample(even, at, fall).rgb; float row = place.r * 5.3125, lies = 0.045 * row + 0.05 * max(0.0, row - 2.0), bright = 0.0;
    for (int j = max(1, int(row - (soft > 0.0 ? -0.25 : 0.75))); j < 6; j++) {
        float e = float(j), there = smoothstep(e - 0.75, e - 0.25, row); if (there <= 0.0) break;
        float n = mistTile(cloud, q * float2(0.50, 1.70) * (0.70 + 0.22 * e) - float2(T * 0.052 / (0.7 + 0.45 * e), T * 0.0030) + float2(0.37, 0.61) * e, 0.0), own = smoothstep(e + 0.75, e + 0.25, row);
        float much = smoothstep(0.34, 0.74, n) * there * mix(0.10, 0.05 + 1.5 * ((j & 1) ? place.g : place.b), own) * (0.45 + 0.15 * e); lies += much; bright += much * n;
    }
    bright = lies > 0.001 ? bright / lies : 0.0;
    c = mix(open * (0.30 + 1.25 * bright) / (0.16 + 1.55 * heap) * mix(0.55, 1.0, saturate(row / 5.0)), c, exp(-lies)) + rooms * exp(-1.6 * lies);
    // (The lamps go sooner than the walls do: else a pane would hang in the fog with no house round it.)
    // The cloud before it: none before the near trees, and up the slope more and more, down to a ragged edge that comes and goes.
    float back = smoothstep(0.16, 0.46, far_), base = 0.70 + 0.55 * (a - 0.5), thick = fog * (0.25 + 1.6 * a) + 5.0 * smoothstep(0.72, 0.95, far_) + back * (3.4 * smoothstep(base, base + 0.30, high + 0.42 * (b - 0.5)) + 0.55 * smoothstep(0.50, 0.85, b));
    if (thick > 0.02 && soft <= 0.0) air = mist2Far(uv, open, across, k, cloud);   // (In the water they are not looked for: the thin strip of light between two of them was drawn out into fine lines there.)
    c = mix(air, c, exp(-thick));
    // Thin mist at the foot of the trees, going the other way.
    return mix(c, (k.two * k.swell + k.low) * 0.62, mist2Lies(uv, uv.y - mistShore, k, cloud));
}
fragment half4 wlMistyLake2Background(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> hill [[texture(0)]], texture2d<float> depth [[texture(1)]], texture2d<float> lamps [[texture(2)]], texture2d<float> owners [[texture(3)]], texture2d<float> cloud [[texture(4)]], texture2d<float> ripple [[texture(5)]], texture2d<float> rows [[texture(6)]]) {
    // As wide as the screen; a taller one has more cloud and more water, as far as 4 to 3. Past that the sides go:
    // the lake has no more to show.
    float2 p = at2(in.position, u) * mistFit(u), uv = float2(p.x / mistWide + 0.5, 0.5 - p.y); float t = u.time;
    Mist2Sky k; k.rest = s.state.y; k.drift = 1.32 * t + 0.20 * u.flow; k.swell = mix(0.58 + 0.16 * lowNow(s), 0.72 + 0.08 * sin(t * 0.3), k.rest); { float hit = 0.0; for (int j = 0; j < 3; j++) { float4 e = s.hits[j]; if (e.x < 1.2) hit += e.y * exp(-e.x * 5.0); } k.gap = mix(0.34 + 0.55 * lowNow(s) * lowNow(s) + 0.35 * (mist2Fresh(s, 0.07) + mist2Fresh(s, 0.13)) + 0.45 * s.kick + 0.75 * hit, 0.80 + 0.22 * sin(t * 0.37), k.rest); } k.voice = mix(2.3 * sungNow(s), 0.22 + 0.12 * sin(t * 0.23), k.rest);
    k.low = float3(0.030, 0.050, 0.098); k.one = album(stops, 0.0, 0.52) * 0.36; k.two = album(stops, 1.7, 0.54) * 0.33; k.three = album(stops, 3.4, 0.51) * 0.37; k.inside = mix(album(stops, 1.7, 0.74), float3(1.0, 0.86, 0.74), 0.25) * 0.34;
    // (An album without colour has the hour's own: blue, and a little rose where the sun went.)
    float colour = 0.0; for (int j = 0; j < 5; j++) colour = max(colour, length(stops[j].yz)); float plain = smoothstep(0.060, 0.020, colour);
    k.one = mix(k.one, float3(0.040, 0.070, 0.165), plain); k.two = mix(k.two, float3(0.135, 0.070, 0.115), plain); k.three = mix(k.three, float3(0.036, 0.092, 0.140), plain); k.inside = mix(k.inside, float3(0.27, 0.17, 0.19), plain);
    float d = uv.y - mistShore;
    if (d < 0.0) return finish(mist2Scene(uv, 0.0, u, stops, s, k, MISTS) * 1.28, in.position, u);
    // The lake, as a plane two metres under the eye: how far off this is, and how far across.
    float close = 1.0 / (d + 0.008), px = mistFit(u) / tall(u), wind = waterWind(s); float2 on = float2((uv.x - 0.5) * mistWide, 1.9) * 2.0 * close, foot = float2(2.0, on.y) * px * close;
    // The wind does not lie on all of it: broad patches of it wander over the lake, streaked at their edges, and between them it is nearly glass.
    constexpr sampler tile(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8)); float2 field = on * float2(0.0130, 0.0062); float broad = mistTile(cloud, field + float2(-0.0050, 0.0036) * t, 1.0), streak = cloud.sample(tile, on * float2(0.050, 0.026) + float2(0.0110, 0.0070) * t, gradient2d(float2(foot.x * 0.050, 0.0), float2(0.0, foot.y * 0.026))).r;
    float blows = smoothstep(0.26, 0.78, 0.60 * broad + 0.40 * streak + 0.10 * (wind - 0.3));
    Water w = water(on, foot, t, 0.0030 + 0.0090 * wind, (0.0020 + 0.0290 * wind) * (0.35 + 1.00 * blows));
    // A mirror that leans shows what stands twice as much higher or lower; one ruffled finer than one can see draws it out, and shows more of what is high.
    float rough = 3.8 * sqrt(w.fine), bend = 3.8 * mix(w.broad.y, w.lean.y, 0.55), torn = 3.8 * abs(w.lean.y - w.broad.y); float2 there = float2(uv.x + 1.4 * d * w.lean.x, mistShore - abs(d + bend) - 0.60 * rough);
    float3 c = mist2Scene(there, 0.006 + 0.030 * d + 0.7 * rough + 0.5 * torn, u, stops, s, k, MISTS);
    // Of the small steep ripples far off one sees mostly the sides that face this way, and in them the sky over the hill.
    float3 sky = mist2Air(float2(uv.x, 0.235), 0.62 + 6.0 * w.lean.y, 0.5, k, s) * 0.80; c = mix(c, sky, 0.55 * smoothstep(0.04, 0.36, rough) * (0.15 + 0.85 * smoothstep(0.26, 0.80, streak + 3.0 * w.lean.y)) * smoothstep(0.0, 0.030, d));
    // Further down you look into it more than at it.
    float down = clamp(0.525 * d + 0.95 * 3.8 * w.lean.y * smoothstep(0.02, 0.16, d), 0.0, 1.0), mirror = 0.02 + 0.98 * pow(1.0 - down, 5.0); c = mix(k.low * 0.10, c, mirror) * mix(1.0, 0.60, smoothstep(0.12, 0.42, d));
    // Hats: here and there a ripple that has the light on it turns a little further into it.
    float2 cell = on * float2(2.2, 1.1) * float2(1.0, 13.0 * close / (13.0 * close + 30.0)), of = floor(cell), in_ = fract(cell) - 0.5; float spark = glint(s, hash1(of), 0.10) * smoothstep(0.10, 0.40, d);
    c += c * spark * 2.6 * smoothstep(0.0, 0.010, w.lean.y) * smoothstep(0.5, 0.1, length(in_));
    // The mist that lies on it, and who flies there.
    float2 birds = mistBirds(uv + float2(0.0, 0.05 * w.lean.y), d, t, mistFit(u) / tall(u)); c *= 1.0 - 0.45 * birds.y;
    c = mix(c, (k.two * k.swell + k.low) * 0.62, mist2Lies(uv, d, k, cloud)); c = mix(c, k.low * 0.20, 0.88 * birds.x);
    return finish(c * 1.28, in.position, u);
}

// MARK: - Thunderstorm

// ----------------------------------------------------------------- storm
// An old bare tree on a low hill just after sunset, and a storm coming up behind it: a cloud seven kilometres high,
// photographed once for every light inside it, with the field each light falls on. The notes glow in it from left to
// right, low to high; a kick is lightning inside it, each time somewhere else; now and then a snare is a bolt; the voice is the
// strip of evening under it, and the bass the wind.
//<table
constant float3 stmWay[9] = { float3(-0.474, 0.866, 0.158), float3(-0.344, 0.902, 0.262), float3(-0.151, 0.962, 0.226), float3(0.035, 0.917, 0.398), float3(0.296, 0.898, 0.324), float3(0.351, 0.833, 0.428), float3(0.511, 0.833, 0.212), float3(-0.394, 0.918, 0.039), float3(0.478, 0.877, 0.056) };   // the way to each light: right, away, up
//table>
struct StmView { float2 scale, mid; };
static StmView stmView(U u) {
    float wide = u.size.x / u.size.y, own = 16.0 / 9.0; StmView v; v.scale = wide > own ? float2(1.0, own / wide) : float2(wide / own, 1.0);
    v.mid = float2(clamp(mix(0.652, 0.60, smoothstep(0.32, 0.70, v.scale.x)), 0.5 * v.scale.x, 1.0 - 0.5 * v.scale.x), clamp(0.590, 0.5 * v.scale.y, 1.0 - 0.5 * v.scale.y)); return v;
}
static float stmMean(S s, int from, int to) { float v = 0.0; for (int k = from; k < to; k++) v += s.bands[k]; return v / float(to - from); }
static float3 stmGel(float3 c, float much) { float g = dot(c, float3(0.2126, 0.7152, 0.0722)); return max(0.0, mix(float3(g), c, much)); }
/// A black and white cover gives no colours: then the evening is as warm as a bulb and the cloud as cool as a window.
static float3 stmWhites(float3 c, float cool, Stops stops) {
    float much = 0.0; for (int k = 0; k < 5; k++) much += 0.2 * length(stops[k].yz); float g = dot(c, float3(0.2126, 0.7152, 0.0722)); return mix(c, g * mix(float3(1.42, 0.92, 0.50), float3(0.62, 1.00, 1.55), cool), smoothstep(0.030, 0.010, much));
}
/// How hard the wind blows: as loud as the bass is, and never quite still.
static float stmWind(U u, S s) { return mix(0.16 + 0.95 * stmMean(s, 2, 12), 0.42 + 0.16 * sin(u.flow * 0.45), s.state.y); }
/// A gust that runs over the field from the left, 0 to 1, at `x` metres across and `y` away.
static float stmGust(float x, float y, U u) { return noise1(float2(x * 0.11 - u.flow * 0.85, y * 0.075 + u.flow * 0.10)) * 0.65 + noise1(float2(x * 0.37 - u.flow * 1.9, y * 0.21 + 7.0)) * 0.35; }
/// A flash: all of it at once, half gone in an eighth of a second.
static float stmFlash(float age) { return age < 0.5 ? exp(-age * 5.6) * smoothstep(0.5, 0.36, age) : 0.0; }
/// How bright a stroke stands: with music all at once; with none, about one in four of them comes at all, and only as a weak glow that swells and goes.
static float stmStroke(float4 e, float rest) {
    float swell = fract(e.w * 11.3) < 0.27 && e.x < 2.5 ? 0.42 * smoothstep(0.0, 0.55, e.x) * exp(-max(0.0, e.x - 0.55) * 2.2) * smoothstep(2.5, 1.9, e.x) : 0.0; return e.y * mix(stmFlash(e.x), swell, rest);
}
/// Every light there is, as it burns now: seven in the cloud, two bolts far behind, the strip of evening, the sky.
struct StmLamps { float3 at[11]; };
/// What the wind does to the grass that is at `uv`: how far its picture is carried, how hard a gust is on it, how high on its blade
/// this dot is, and whether it stands before the tree. The feet stay where they are; what is higher goes further, and further again
/// the nearer it is. `field`: how high (a root, 1 = a metre), how far off (by doublings, 3 m to 400), before the tree.
struct StmBlown { float2 by; float gust, high, before; };
constant float stmFieldTop = 0.640, stmFieldFrom = 0.688;
static StmBlown stmBlown(float2 uv, float wind, U u, texture2d<float> field) {
    constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge); float2 at = float2(uv.x, (uv.y - stmFieldTop) / (1.0 - stmFieldTop)); StmBlown b;
    float3 m = field.sample(soft, at, level(0.0)).rgb; float d = 3.0 * exp2(field.sample(soft, at, level(3.0)).g * 7.06), near = smoothstep(150.0, 50.0, d), wide = d * 1.636, deep = 13.0 * log2(1.0 + d / 9.0); b.gust = stmGust((uv.x - 0.5) * 1.636 * deep, deep, u);   // (Distances pressed together: far off a metre is less than a dot, and what changes from dot to dot would crimp the blades.)
    // A gust lays it over and it comes back; every tuft shakes a little by itself.
    float t = u.time, own = noise1(float2(uv.x * 23.0 - t * 0.9, deep * 0.45 + 3.0)) - 0.5, go = wind * (0.46 * (b.gust - 0.34) + 0.13 * own + 0.018 * sin(t * 5.2 + uv.x * 50.0 + deep * 0.6)) * near;
    float h = m.r * m.r; b.by = float2(go * h / wide, abs(go) * h * 0.22 / wide); at.x -= kept(uv, b.by).x; m = field.sample(soft, at, level(0.0)).rgb; h = m.r * m.r; b.high = h; b.by = float2(go * h, -abs(go) * h * 0.30) / float2(wide, wide * 9.0 / 16.0); b.by = kept(uv, b.by); b.before = 0.0; return b;
}
static StmLamps stmLamps(U u, Stops stops, S s) {
    StmLamps l; float rest = s.state.y, f = u.flow;
    for (int k = 0; k < 7; k++) { float x = 0.05 + 0.130 * float(k), v = softStand(s, x), still = 0.30 + 0.30 * sin(f * (0.42 + 0.05 * float(k)) + float(k) * 2.4); l.at[k] = stmWhites(stmGel(album(stops, 0.02 + 0.17 * float(k), 0.62), 1.10), 0.80, stops) * mix(0.021 + 0.162 * v * v * v + 0.03 * v, max(0.0, still) * 0.17, rest); }
    float3 white = mix(stmGel(album(stops, 1.0, 0.92), 1.2), float3(0.92, 0.95, 1.12), 0.45);
    // (A kick is behind the tree more often than elsewhere.)
    { float4 e = s.flash; float much = e.x > 2.5 || e.y <= 0.0 ? 0.0 : max(0.0, stmStroke(e, rest)); const int most[10] = { 4, 2, 5, 1, 4, 3, 6, 4, 0, 2 }; int a = most[int(fract(e.w * 7.7) * 10.0)], b = clamp(a + (fract(e.w * 13.0) < 0.5 ? -1 : 1), 0, 6); l.at[a] += white * much * 0.85; l.at[b] += white * much * 0.26; }
    l.at[7] = l.at[8] = 0.0; for (int k = 8; k < 12; k++) { float4 e = s.hits[k]; if (e.x > 0.5 || e.y <= 0.0 || fract(e.w * 23.7) > 0.42) continue; l.at[fract(e.w * 5.3) < 0.5 ? 7 : 8] += white * e.y * stmFlash(e.x) * 0.30; }
    float voice = 0.55 * stmMean(s, 20, 44) + 0.45 * sungNow(s); l.at[9] = stmWhites(stmGel(album(stops, 2.0, 0.74), 1.15), 0.0, stops) * mix(0.15 + 1.00 * pow(voice, 1.35), 0.38 + 0.14 * sin(f * 0.5), rest); l.at[10] = stmGel(mix(album(stops, 2.0, 0.52), album(stops, 3.4, 0.50), 0.35), 0.75) * 0.085; return l;
}
/// All of it together, as it falls on a blade of grass or a drop: said shortly, for the many that ask.
static float3 stmAll(U u, Stops stops, S s) {
    float v = 0.0, flash = 0.0; for (int k = 0; k < 6; k++) { float n = s.standing[4 + 9 * k]; v += n * n / 6.0; } flash = max(0.0, stmStroke(s.flash, s.state.y));
    float3 white = mix(album(stops, 1.0, 0.92), float3(0.92, 0.95, 1.12), 0.45); return album(stops, 0.5, 0.60) * mix(0.024 + 0.20 * v * v, 0.050, s.state.y) + white * flash * 0.40 + album(stops, 2.0, 0.70) * mix(0.010 + 0.05 * sungNow(s), 0.030, s.state.y) + album(stops, 3.4, 0.52) * 0.016;
}
struct StmInk { float4 position [[position]]; float3 a0 [[flat]]; float3 a1 [[flat]]; float3 a2 [[flat]]; float3 a3 [[flat]]; float3 a4 [[flat]]; float3 a5 [[flat]]; float3 a6 [[flat]]; float3 b0 [[flat]]; float3 b1 [[flat]]; float3 strip [[flat]]; float3 sky [[flat]]; float3 far [[flat]]; float wind [[flat]]; float2 uv; };
static StmInk stmInk(float2 uv, U u, Stops stops, S s) {
    StmInk o; StmLamps l = stmLamps(u, stops, s); o.a0 = l.at[0]; o.a1 = l.at[1]; o.a2 = l.at[2]; o.a3 = l.at[3]; o.a4 = l.at[4]; o.a5 = l.at[5]; o.a6 = l.at[6]; o.b0 = l.at[7]; o.b1 = l.at[8]; o.strip = l.at[9]; o.sky = l.at[10]; o.far = stmGel(mix(album(stops, 2.0, 0.34), album(stops, 3.0, 0.30), 0.35), 1.1); o.wind = stmWind(u, s); o.uv = uv;
    StmView v = stmView(u); float2 q = (uv - v.mid) / v.scale; o.position = float4(q.x * 2.0, -q.y * 2.0, 0.0, 1.0); return o;
}
VERT(wlStormVertex, StmInk) { float2 corner = float2(float((v << 1) & 2), float(v & 2)); StmView w = stmView(u); StmInk o = stmInk((float2(corner.x, 1.0 - corner.y) - 0.5) * w.scale + w.mid, u, stops, s); o.position = float4(corner * 2.0 - 1.0, 0.0, 1.0); return o; }
/// Bright parts are pressed, as film does, and only the very brightest goes white.
static float3 stmLit(float3 ink, float v) { return ink * v; }
/// The light that comes through one of the lamps at `x` across: which of them stands there.
static float3 stmNear(StmInk in, float x) {
    float3 c = 0.0; const float at[7] = { 0.20, 0.31, 0.44, 0.545, 0.655, 0.72, 0.83 }; float3 l[7] = { in.a0, in.a1, in.a2, in.a3, in.a4, in.a5, in.a6 }; for (int k = 0; k < 7; k++) { float d = (x - at[k]) * 5.0; c += l[k] * exp(-d * d); }
    return c + (in.b0 * exp(-pow((x - 0.25) * 4.0, 2.0)) + in.b1 * exp(-pow((x - 0.80) * 4.0, 2.0)));
}
/// A bolt: a crooked line of short straight pieces out of the cloud's foot down to the ground, and what forks off it, never the same twice.
/// (How far a dot is from a piece is measured straight, not sideways: where it ran nearly level it fell apart into dots.)
constant float stmBoltTop = 0.605, stmBoltStep = 0.0034;
static float2 stmCorner(float own, float j) {      // where its `j`-th corner is, in heights of the picture, from `x0` across
    float seed = own * 97.0, x = 0.0, a = 0.034, w = 0.052; for (int k = 0; k < 4; k++) { x += a * (noise1(float2(j * w + seed, 3.0 + 7.0 * float(k))) - 0.5); a *= 0.56; w *= 2.3; }
    float2 h = hash2(float2(j, floor(own * 733.0) + 41.0)) - 0.5; return float2(x + 0.0042 * h.x + (fract(own * 71.0) - 0.5) * 0.0016 * j, stmBoltTop + stmBoltStep * (j + 0.6 * h.y));
}
static float stmPiece(float2 p, float2 a, float2 b) { float2 w = b - a, v = p - a; return length(v - w * saturate(dot(v, w) / max(1e-9, dot(w, w)))); }
/// `veil`: how much cloud is before it here, 0 to 1. In there it is a weak soft light, and it comes out of it bit by bit.
static float stmBolt(float2 p, float own, float age, float px, float veil) {
    float x0 = fract(own * 5.3) < 0.5 ? 0.12 + 0.20 * fract(own * 31.0) : 0.74 + 0.20 * fract(own * 31.0); p.x = (p.x - x0) * 16.0 / 9.0; if (abs(p.x) > 0.15 || p.y < stmBoltTop) return 0.0;
    float j = floor((p.y - stmBoltTop) / stmBoltStep), d = 1.0; float2 c = stmCorner(own, max(0.0, j - 1.0)); for (int k = 0; k < 3; k++) { float2 e = stmCorner(own, max(0.0, j + float(k))); d = min(d, stmPiece(p, c, e)); c = e; }
    float out = (1.0 - veil) * (1.0 - veil), bright = exp(-pow(d / (px * (0.66 + 1.8 * veil)), 2.0)) * out + 0.075 * exp(-d / 0.0075) * veil * smoothstep(1.0, 0.55, veil);
    // Six forks, long ones and short ones, each from a corner of the line or of the fork before it; they thin out and end.
    float2 from = 0.0; float side = 1.0, lean = 0.0; for (int b = 0; b < 6; b++) {
        float n = float(b), h = hash1(float2(floor(own * 911.0), n + 3.0)), g = hash1(float2(floor(own * 911.0), n + 23.0)), many = floor(5.0 + 13.0 * g * g), step_ = 0.0026 + 0.0012 * h, room = 517.0 * h; bool twig = b == 2 || b == 5;
        if (!twig) { float at = 12.0 + floor(21.0 * fract(h * 7.0 + n * 0.37)); from = stmCorner(own, at); side = stmCorner(own, at + 4.0).x > from.x ? -1.0 : 1.0; lean = 0.0; } else many = floor(many * 0.5) + 3.0;   // (away from where the line goes on: they never cross)
        float2 start = from; float slope = lean + side * (0.0014 + 0.0032 * fract(g * 5.0)), i = floor((p.y - start.y) / step_), near = 1.0; lean = slope; from = start + float2(slope * 3.0 + 0.0052 * (hash1(float2(3.0, room)) - 0.5), step_ * 3.0);
        if (i < -1.0 || i > many || abs(p.x - start.x) > 0.10) continue;
        float2 q = 0.0; for (int k = 0; k < 4; k++) { float e = clamp(i + float(k) - 1.0, 0.0, many); float2 r = start + float2(slope * e + 0.0052 * (hash1(float2(e, room)) - 0.5) * min(1.0, e), step_ * e); if (k > 0) near = min(near, stmPiece(p, q, r)); q = r; }
        float left = 1.0 - saturate((p.y - start.y) / (step_ * many)); bright += exp(-pow(near / (px * 0.68), 2.0)) * (twig ? 0.24 : 0.42) * (0.12 + 0.88 * left) * out;
    }
    return bright * (age < 0.03 ? 1.0 : exp(-(age - 0.03) * 13.0)) * smoothstep(0.24, 0.18, age);
}
fragment half4 wlStormBackground(StmInk in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> one [[texture(0)]],
                                 texture2d<float> two [[texture(1)]], texture2d<float> three [[texture(2)]], texture2d<float> four [[texture(3)]], texture2d<float> field [[texture(5)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge); float2 uv = in.uv; gradient2d g(dfdx(uv), dfdy(uv)); float f = u.flow; float3 a, b, c, d, grass = 1.0;
    if (uv.y < stmFieldFrom) {
        // The cloud turns and boils, slowly: two pictures of it, each carried along a little way, one always fading into the other.
        float high = smoothstep(0.62, 0.20, uv.y), still = smoothstep(stmFieldFrom, 0.60, uv.y); float2 curl = float2(noise1(uv * float2(7.0, 5.0) + 3.0) - 0.5, noise1(uv * float2(7.0, 5.0) + 31.0) - 0.5), way = (float2(mix(0.010, 0.017, high) * mix(0.6, 1.0, smoothstep(0.2, 0.8, uv.x)), -0.006 * high) + curl * 0.022) * still; float t = f * 0.085, p = fract(t), q = fract(t + 0.5), w = 1.0 - abs(2.0 * p - 1.0); w = w * w * (3.0 - 2.0 * w);
        float2 from = uv - way * (p - 0.5), to = uv - way * (q - 0.5); a = mix(two.sample(fine, to, g).rgb, two.sample(fine, from, g).rgb, w); b = a; a = mix(one.sample(fine, to, g).rgb, one.sample(fine, from, g).rgb, w); c = mix(three.sample(fine, to, g).rgb, three.sample(fine, from, g).rgb, w); d = mix(four.sample(fine, to, g).rgb, four.sample(fine, from, g).rgb, w);
    } else {
        // The wind goes over the grass in waves: it leans, and turns its pale side up.
        StmBlown w = stmBlown(uv, in.wind, u, field); float2 at = uv - w.by; a = one.sample(fine, at, g).rgb; b = two.sample(fine, at, g).rgb; c = three.sample(fine, at, g).rgb; d = four.sample(fine, at, g).rgb;
        float tip = smoothstep(0.05, 0.55, w.high), shine = max(0.25, 1.0 + (w.gust - 0.44) * 2.1 * in.wind * (0.35 + 0.65 * tip)); a *= sqrt(shine); b *= sqrt(shine); c *= sqrt(shine); d.rg *= sqrt(shine); grass = mix(float3(0.84, 0.96, 1.06), float3(1.26, 1.02, 0.70), tip);   // (Straw: pale and dry at the tips.)
    }
    a *= a * 6.0; b *= b * 6.0; c *= c * 6.0; d.rg *= d.rg * 6.0;   // (They hold doublings of light: its core is hundreds of times as bright as what it lights.)
    // A flash does not light all of its part of the cloud alike: other billows each time.
    float patch_ = 1.0; { float4 e = s.flash; if (e.x < 0.5 && uv.y < 0.70) patch_ = mix(1.0, 0.35 + 1.5 * smoothstep(0.30, 0.70, noise1(uv * float2(9.0, 6.0) + e.w * 57.0)), stmFlash(e.x) * min(1.0, e.y * 1.5) * (1.0 - s.state.y)); }
    float open = 1.0 - d.b, low = smoothstep(0.40, 0.745, uv.y); if (uv.y < 0.7525) open = max(0.0, open * 1.05 - 0.05);   /* (The picture's own grain let the last light through the far trees in bright specks.) */
    float3 o = open * (in.far * 0.34 * (0.12 + 0.88 * low * low) + stmLit(in.strip, 1.5 * exp(-pow(max(0.0, 0.745 - uv.y) * 21.0, 1.15))) * smoothstep(0.80, 0.74, uv.y));
    o += (stmLit(in.a0, a.r) + stmLit(in.a1, a.g) + stmLit(in.a2, a.b) + stmLit(in.a3, b.r) + stmLit(in.a4, b.g) + stmLit(in.a5, b.b) + stmLit(in.a6, c.r)) * patch_ + stmLit(in.b0, c.g) + stmLit(in.b1, c.b) + stmLit(in.strip, d.r) * mix(0.15, 0.55, smoothstep(0.70, 0.76, uv.y)) + stmLit(in.sky, d.g); o *= mix(float3(1.0), grass, d.b);
    if (uv.y > 0.52 && uv.y < 0.76) {
        // Bolts, behind the rain and out of the cloud's foot.
        float px = u.size.y > 0.0 ? 1.15 / tall(u) * stmView(u).scale.y : 0.001; for (int k = 8; k < 12; k++) { float4 e = s.hits[k]; if (e.x > 0.24 || e.y <= 0.0 || fract(e.w * 23.7) > 0.42) continue; float veil = smoothstep(0.668, 0.624, uv.y + 0.022 * (noise1(uv * float2(30.0, 60.0)) - 0.5)) * (1.0 - open); o += float3(3.4, 3.5, 4.0) * stmBolt(uv, e.w, e.x, px, veil) * (0.6 + 0.6 * e.y) * mix(1.0, smoothstep(0.25, 0.95, open), smoothstep(0.685, 0.700, uv.y)); }
        // Rain falls out of the cloud in curtains that the wind carries along: one or two broad ones and a thin one, with soft sides, thickest where they leave the cloud. (They were a row of bars, all as wide.)
        float drift = f * 0.020, fall = max(0.0, uv.y - 0.60), slant = fall * 0.16 + fall * fall * 0.9 * noise1(float2(uv.x * 2.0, 4.0)), x = uv.x + slant - drift, broad = noise1(float2(x * 2.3, 1.0 + f * 0.012)), thin = noise1(float2(x * 6.1, 9.0 + f * 0.02));
        float curtain = smoothstep(0.42, 0.80, broad + 0.30 * (thin - 0.5) + 0.12 * (noise1(float2(x * 17.0, 5.0)) - 0.5)) * mix(1.0, 0.45 + 0.75 * thin, smoothstep(0.63, 0.735, uv.y)), strands = 0.90 + 0.20 * noise1(float2(x * 60.0, uv.y * 2.0 - f * 0.5)) * (0.5 + noise1(float2(x * 21.0, uv.y * 3.0)));
        curtain = max(curtain, (0.34 + 0.34 * broad) * smoothstep(0.70, 0.64, uv.y));   // (a thin veil of it hangs everywhere under the cloud's foot)
        float thick = curtain * strands * smoothstep(0.55, 0.63, uv.y) * smoothstep(0.752, 0.725, uv.y); thick *= mix(1.0, open, smoothstep(0.685, 0.700, uv.y)); o = mix(o, stmNear(in, uv.x) * 0.20 + in.strip * 0.10 + in.far * 0.03, saturate(thick * 0.72));
    }
    return finish(o * 1.25, in.position, u);
}
// The tree, line by line, so that the wind can have it: every bough gives along its own length and carries what grows on it. The picture is no
// picture but a list (three bytes a dot, six dots an entry): first the boughs, then the points of every tube, far ones first. (It was one flat
// picture, pulled about as a sheet. The owner, 28 Dec 2026: "its like its been animated like those manga panels and puppet tool in AE".)
constant uint stmBoughs = 1653, stmRow = 384; constant float3 stmMid = float3(9.88, -0.82, 42.71); constant float stmHalf = 8.2, stmLens = 0.611111, stmGives = 0.080;
static uint3 stmDot(texture2d<float> tree, uint k) { return uint3(tree.read(uint2(k % stmRow, k / stmRow)).rgb * 255.0 + 0.5); }
static float3 stmPlace(uint3 a, uint3 b) { return (float3(float(a.x * 256 + a.y), float(a.z * 256 + b.x), float(b.y * 256 + b.z)) / 65535.0 * 2.0 - 1.0) * stmHalf + stmMid; }
/// A slow wandering between -1 and 1, without a corner or a stop in it.
static float stmWander(float x, float own) {
    float i = floor(x), f = x - i, g = 1.0 - f; return (dot(float3(hash1(float2(i, own)), hash1(float2(i + 1.0, own)), hash1(float2(i + 2.0, own))), float3(g * g, 1.0 + 2.0 * f * g, f * f)) - 1.0) * 1.35;
}
/// The gusts that are over the tree or have just gone: how long ago each came in from the left, how strong, how soon it is over, its own number.
/// They come by the clock, not by the notes, small ones often and a hard one now and then: how full the song has been for a while only says how
/// many of them come, and how hard. With no song a light wind is left.
struct StmGale { float4 gust[4]; float top[4]; float air; };
constant float stmEvery = 2.3, stmRise = 4.6;
static StmGale stmGale(U u, S s) {
    StmGale g; float full = mix(s.info.z, 0.42, s.state.y), hard = mix(0.32 + 0.88 * full * full, 0.44, s.state.y) * (1.0 - 0.7 * s.state.x), n = floor(u.time / stmEvery); g.air = 0.08 + 0.10 * hard;
    for (int k = 0; k < 4; k++) {
        float m = n - float(k), when = hash1(float2(m, 3.0)), big = hash1(float2(m, 7.0)), need = hash1(float2(m, 13.0)), age = u.time - (m + 0.85 * when) * stmEvery;
        g.gust[k] = float4(age, hard * mix(0.16, 1.15, big * big) * smoothstep(0.9 * need - 0.34, 0.9 * need + 0.16, full) * smoothstep(3.1 * stmEvery, 2.4 * stmEvery, age), mix(1.9, 0.62, hash1(float2(m, 19.0))), fract(m * 0.0618034) * 97.0);
        // (A gust swells in a quarter of a second and dies away in one or two: two fallings off, one from the other. `top`: how high that comes.)
        float fall = g.gust[k].z; g.top[k] = 1.0 / (pow(stmRise / fall, -fall / (stmRise - fall)) * (1.0 - fall / stmRise));
    }
    return g;
}
/// Which way bough `b` is pressed now and how hard. A gust pushes it over; it comes back as a spring does, a little past where it stood, and
/// settles: the long and thick ones slowly, the twigs at once. While there is wind it also shakes, each in its own time and never evenly.
static float3 stmPress(StmGale g, float takes, float reached, float own, float time) {
    float fast = 6.2832 / takes, thin = smoothstep(2.0, 0.40, takes), soft = mix(0.17, 0.13, thin), swing = fast * sqrt(1.0 - soft * soft), air = g.air; float3 push = float3(0.45 * g.air, 0.0, 0.0);
    for (int k = 0; k < 4; k++) {
        float hard = g.gust[k].y; if (hard < 0.002 || g.gust[k].x < reached) continue;
        float one = hash1(float2(own, g.gust[k].w)), two = fract(one * 61.7), three = fract(one * 13.3), age = g.gust[k].x - reached - 0.45 * three; if (age <= 0.0) continue;
        // (What a damped spring makes of each falling off is known.)
        float fall = g.gust[k].z, a = fast * fast / (fall * fall - 2.0 * soft * fast * fall + fast * fast), b = fast * fast / (stmRise * stmRise - 2.0 * soft * fast * stmRise + fast * fast), ea = exp(-fall * age), eb = exp(-stmRise * age), es = exp(-soft * fast * age);
        float x = b - a, y = (fall * a - stmRise * b + soft * fast * x) / swing, bend = (a * ea - b * eb + es * (x * cos(swing * age) + y * sin(swing * age))) * g.top[k];
        push += hard * bend * float3(0.35 + 1.1 * one, 1.1 * (two - 0.5), 1.4 * (one - 0.5)); air += hard * (ea + es - ea * es) * (1.0 - eb) * (1.0 - eb);
    }
    float t = time * 0.62 / takes, w = stmWander(t, own), v = stmWander(t + 5.0, own + 211.0), p = fast * time + own, shake = air * mix(1.3, 13.0, thin * thin);
    return push + shake * float3(w * cos(p) + v * sin(p), 0.75 * (v * cos(p * 1.18) - w * sin(p * 1.18)), 0.0);
}
struct StmBark { float4 position [[position]]; float2 uv, grain, soft; float side, thick, whole; half3 left, middle, right, straw; };
/// Turned by a small `way`: about it, and as far as it is long.
static float3 stmTurned(float3 v, float3 way) { float3 c = cross(way, v); return v + c + 0.5 * cross(way, c); }
/// The point at `at`, which goes `share` of the way with bough `b`, about `about`, and with all that carries it: where the wind has it now. `turn`: how far it has turned in all.
static float3 stmBlownTo(float3 at, float3 about, float share, uint b, StmGale g, float time, texture2d<float> tree, thread float3 &turn) {
    turn = 0.0;
    for (int k = 0; k < 12; k++) {
        uint e = b * 6; uint3 on = stmDot(tree, e + 2), own = stmDot(tree, e + 4); float3 way = float3(stmDot(tree, e + 3)) / 127.5 - 1.0; float n = float(b);
        float3 bend = cross(way, stmPress(g, exp2(float(own.g) / 63.75 - 2.0), float(own.b) / 255.0 * 1.5 + 0.12 * hash1(float2(n, 77.0)), n, time)) * (float(own.r) / 102.0 * stmGives); bend *= share / sqrt(1.0 + 12.0 * dot(bend, bend));   // (never further than it could without breaking)
        at = about + stmTurned(at - about, bend); turn += bend; if (b == 0) break;
        about = stmPlace(stmDot(tree, e), stmDot(tree, e + 1)); share = float(on.r) / 255.0; b = on.g * 256 + on.b;
    }
    return at;
}
/// The light on bark that faces right by `f.x` and up by `f.y`, from every lamp there is. The cloud stands over the tree, not only behind: its light comes round the edges of the boughs.
static float3 stmOnBark(float2 f, thread const float3 *l) {
    float3 n = float3(f.x, 0.0, f.y); n.y = -sqrt(max(0.02, 1.0 - n.x * n.x - n.z * n.z)); n = normalize(n); float3 o = l[10] * 0.030 * (0.6 + 0.4 * n.z) + l[9] * 0.014 * (0.3 + 0.7 * saturate(-n.z * 0.4 + 0.6 * abs(n.x)));
    for (int k = 0; k < 9; k++) { float d = saturate(dot(n, normalize(stmWay[k] * float3(1.0, 0.35, 1.6))) * 0.85 + 0.15), e = d * d, h = e * e; o += l[k] * (0.16 * e + 0.42 * h * h * d); } return o;
}
vertex StmBark wlStormTree(uint v [[vertex_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> tree [[texture(4)]]) {
    uint n = v / 2, e = (stmBoughs + n) * 6; float side = v % 2 == 0 ? -1.0 : 1.0; uint3 c = stmDot(tree, e + 4);
    // (An entry of nothing leads from one tube to the next: the last corner of the one, the first of the other, and nothing in between.)
    if (c.g == 0) { e = side < 0.0 ? e - 6 : e + 6; side = -side; c = stmDot(tree, e + 4); }
    uint3 d = stmDot(tree, e + 5); float3 rest = stmPlace(stmDot(tree, e), stmDot(tree, e + 1)), turn, at = stmBlownTo(rest, stmPlace(stmDot(tree, e + 2), stmDot(tree, e + 3)), float(c.r) / 255.0, (c.b & 7) * 256 + d.r, stmGale(u, s), u.time, tree, turn);
    // As the camera sees it. `on`: along the tube on the picture; at a bend, between the two ways.
    float2 on = float2(cos(float(d.g) * 0.0245437), sin(float(d.g) * 0.0245437)); float deep = float(d.b) / 127.5 - 1.0, thick = exp2(float(c.g) / 31.875 - 8.0), more = float((c.b >> 3) & 3) * 0.15; more = 1.0 + more * more;
    float3 along = stmTurned(float3(on * sqrt(max(0.04, 1.0 - deep * deep)), deep), turn), look = normalize(at); float2 across = normalize(float2(along.y, -along.x));
    StmView w = stmView(u); float px = u.size.x * u.pixelScale.x / w.scale.x, half_ = thick * stmLens / at.z * px; StmBark o; o.side = side * (half_ + 1.0); o.thick = half_;
    float2 uv = float2(0.5 + stmLens * at.x / at.z, 0.5 - stmLens * 16.0 / 9.0 * at.y / at.z); float2 off = across * o.side * more / px; uv += float2(off.x, -off.y * 16.0 / 9.0); o.uv = uv;
    float2 q = (uv - w.mid) / w.scale; o.position = float4(q.x * 2.0, -q.y * 2.0, 0.0, 1.0); o.grain = rest.xy + across * side * thick; o.soft = float2((c.b >> 6) & 1, (c.b >> 5) & 1); o.whole = 1.0 - float(c.b >> 7);
    // Which way the bark faces at its edge and in its middle: right, and up (the camera looks 13 degrees up).
    along = normalize(along); float3 edge = normalize(cross(look, along)), face = cross(along, edge); edge *= sign(dot(edge.xy, across)); face *= -sign(face.z + 1e-6); float2 e2 = float2(edge.x, edge.y * 0.97437 + edge.z * 0.22495) * 0.92, f2 = float2(face.x, face.y * 0.97437 + face.z * 0.22495);
    // (The light at its two edges and in its middle: between them it goes over as round things do. What is hardly a dot wide has the mean of them.)
    StmLamps l = stmLamps(u, stops, s); float3 one = stmOnBark(f2 * 0.39 - e2, l.at), mid = stmOnBark(f2, l.at), two = stmOnBark(f2 * 0.39 + e2, l.at); mid = mix(0.15 * (one + two) + 0.6 * mid, mid, smoothstep(0.6, 1.6, half_)); float shade = mix(0.55, 1.0, smoothstep(0.8, 3.5, half_)); shade *= 1.25; o.left = finish(one * shade, o.position, u).rgb; o.middle = finish(mid * shade, o.position, u).rgb; o.right = finish(two * shade, o.position, u).rgb;
    o.straw = 0.0h; if (uv.y > stmFieldFrom - 0.02) o.straw = finish(stmOnBark(float2(0.0, 0.8), l.at) * float3(1.10, 1.0, 0.86) * 3.0, o.position, u).rgb; return o;   // (Twigs stand in one another's shade.)
}
fragment half4 wlStormTreeFragment(StmBark in [[stage_in]], U u [[buffer(0)]], S s [[buffer(3)]], texture2d<float> four [[texture(3)]], texture2d<float> field [[texture(5)]]) {
    // How much of the dot is bough: what is thinner than a dot is as faint as it is thin, and never flickers.
    float r = in.thick, a = smoothstep(-1.0, 1.0, r - in.side) - smoothstep(-1.0, 1.0, -r - in.side);
    // (It stands in the grass, not on it: the blades that grow before its foot cover it, and between them one sees bark, not sky.)
    float blades = 0.0; if (in.uv.y > stmFieldFrom && a > 0.004) {
        constexpr sampler near(filter::linear, address::clamp_to_edge); float2 by = stmBlown(in.uv, stmWind(u, s), u, field).by, at = float2(in.uv.x, (in.uv.y - stmFieldTop) / (1.0 - stmFieldTop));
        // (No two blades are as long: `up` is how far this one reaches over the bark.)
        float lean = in.uv.x + (in.uv.y - 0.70) * 0.30 - by.x, up = noise1(float2(lean * 1300.0, 3.0)) * (0.25 + noise1(float2(lean * 170.0, 8.0))) * 0.0085;
        float before = smoothstep(0.08, 0.80, field.sample(near, at).b) * smoothstep(0.75, 1.0, four.sample(near, in.uv - by).b); a *= 1.0 - before;
        blades = saturate(smoothstep(0.50, 0.95, four.sample(near, in.uv - by + float2(0.0, up)).b) - before) * (0.55 + 0.45 * noise1(float2(lean * 1500.0, 5.0)));
    }
    // (A thick bough is round, and old bark is rough. Where it comes out of other wood it has no edge yet: it goes over into that.)
    float x = clamp(0.5 * (max(in.side - 0.7, -r) + min(in.side + 0.7, r)) / r, -1.0, 1.0), rough = 0.0;
    if (r > 1.2) {
        a *= smoothstep(0.0, 1.0, in.whole) * mix(1.0, smoothstep(0.0, 0.8, 1.0 - abs(x)), x < 0.0 ? in.soft.x : in.soft.y);
        rough = (noise1(in.grain * 21.0) - 0.5) * smoothstep(1.2, 5.0, r); x += rough * 0.42 * (1.0 - 0.65 * x * x);
    }
    half3 o = mix(in.middle, x < 0.0 ? in.left : in.right, half(abs(x) * sqrt(abs(x)))) * half(1.0 + 0.6 * rough); o = mix(o, in.straw, half(blades)); return half4(o * half(a), half(a));
}
// The tufts right before us, out of focus: rendered by themselves, lit from the left of the cloud, from its right, by the evening and by the
// sky. (Seven thousand blades were drawn here: "the grass in the thunderstorm layout needs some good ass fixin up too".) The louder the
// bass the lower they lie; the feet are out of sight and stand still, the tips go furthest. On a very wide screen they stay at its foot.
constant float stmFrontTop = 0.74;
struct StmFront { float4 position [[position]]; float2 uv; float shine, up, top; float3 left [[flat]], right [[flat]], strip [[flat]], sky [[flat]]; };
VERT(wlStormFront, StmFront) {
    float2 c = float2(float(v == 1 || v == 2 || v == 4), float(v == 2 || v == 4 || v == 5)); c = (float2(float(n % 48), float(n / 48)) + c) / float2(48.0, 6.0); StmView w = stmView(u); StmLamps l = stmLamps(u, stops, s); StmFront o; float foot = w.mid.y + 0.5 * w.scale.y;   // (Forty-eight by six fields: the wind is told at their corners.)
    o.uv = float2((c.x - 0.5) * w.scale.x + w.mid.x, mix(stmFrontTop, 1.0, c.y)); float2 q = float2(c.x - 0.5, (o.uv.y - 1.0 + foot - w.mid.y) / w.scale.y); o.position = float4(q.x * 2.0, -q.y * 2.0, 0.0, 1.0);
    o.left = l.at[0] + l.at[1] + 0.8 * l.at[2] + 0.5 * l.at[7]; o.right = 0.5 * l.at[2] + l.at[3] + l.at[4] + l.at[5] + l.at[6] + 0.5 * l.at[8]; o.strip = l.at[9]; o.sky = l.at[10];
    float t = u.time, wind = stmWind(u, s), x = (o.uv.x - 0.5) * 4.4, up = saturate((1.04 - o.uv.y) / 0.26), gust = stmGust(x, 2.6, u) - 0.36, own = noise1(float2(x * 2.6 - t * 0.8, o.uv.y * 3.0 + 8.0)) - 0.5, go = wind * (0.085 * gust + 0.030 * own + 0.0035 * sin(t * 2.3 + x * 4.0)); up *= up;
    o.top = o.uv.y; o.uv += float2(-go, 0.45 * abs(go)) * up; o.uv.x = 0.5 + 0.90 * (o.uv.x - 0.5); o.up = up; o.shine = 1.0 + 1.6 * gust * wind; return o;   // (Its picture is wider than the screen: what sways never shows its end.)
}
fragment half4 wlStormFrontFragment(StmFront in [[stage_in]], U u [[buffer(0)]], texture2d<float> front [[texture(6)]]) {
    constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge); float2 uv = in.uv; float y = (uv.y - stmFrontTop) / (1.0 - stmFrontTop) * 0.5; float3 v = front.sample(soft, float2(uv.x, clamp(y, 0.001, 0.498))).rgb; float a = smoothstep(0.012, 0.97, v.g) * smoothstep(stmFrontTop, stmFrontTop + 0.045, in.top); if (a < 0.004) discard_fragment();
    float2 w = front.sample(soft, float2(uv.x, clamp(y, 0.001, 0.498) + 0.5)).rb; v *= v; w *= w; v = v * (0.22 + 1.15 * v); w = w * (0.22 + 1.15 * w); float3 c = (in.left * v.r + in.right * v.b) * 0.115 + in.strip * w.x * 0.045 + in.sky * w.y * 0.085; c *= float3(1.20, 1.0, 0.74) * mix(0.35, 1.75, smoothstep(0.0, 0.60, in.up)) * in.shine;
    half4 o = finish(c * 1.25 / max(a, 0.1), in.position, u); return half4(o.rgb * half(a), half(a));
}
// Rain close to us: hardly there, until lightning is behind it.
struct StmDrop { float4 position [[position]]; float2 at; float3 ink; };
VERT(wlStormRain, StmDrop) {
    float own = hash1(float2(float(n), 5.0)), two = hash1(float2(float(n), 17.0)), three = hash1(float2(float(n), 29.0)); float2 corner = float2(float(v == 1 || v == 2 || v == 4), float(v == 2 || v == 4 || v == 5)); float near = 0.35 + 0.65 * three, wind = stmWind(u, s), y = fract(own * 7.0 + u.time * (1.15 + 1.1 * near)) * 1.3 - 0.15, long_ = 0.030 + 0.055 * near, slant = 0.10 + 0.16 * wind; float wide = u.size.x / u.size.y;
    float2 p = float2((two * 1.3 - 0.15) * wide + slant * (y - 0.5), y), way = normalize(float2(slant, 1.0)), across = float2(way.y, -way.x) * max(0.9 / tall(u), 0.00075 * near); p += way * long_ * (corner.y - 0.5) + across * (corner.x * 2.0 - 1.0); StmDrop o; o.position = float4(p.x / wide * 2.0 - 1.0, 1.0 - p.y * 2.0, 0.0, 1.0); o.at = corner;
    o.ink = (stmAll(u, stops, s) * 0.16 + mix(album(stops, 2.0, 0.80), float3(0.8, 0.9, 1.0), 0.5) * mix(0.10 * pow(stmMean(s, 48, 62), 2.0), 0.012, s.state.y)) * near; return o;   // (The highs are the rain close by.)
}
fragment half4 wlStormRainFragment(StmDrop in [[stage_in]], U u [[buffer(0)]]) { float a = 4.0 * in.at.x * (1.0 - in.at.x) * smoothstep(0.0, 0.5, in.at.y) * smoothstep(1.0, 0.8, in.at.y); return half4(half3(in.ink * a), 0.0h); }

// MARK: - Campfire

// -------------------------------------------------------------- campfire
// A fire in a clearing by a lake at night. Its flames are those of a real burning gas, worked out once by a fluid solver and kept as ninety-six
// moments of it (red the bright skin of the flame, green how hot it is within); seven tongues of it stand side by side over the wood, from the low
// notes at the left to the high ones at the right, each as high as its own is loud. The whole fire rises and spreads with the bass, the voice glows
// in the embers, a kick throws up sparks. (It burned in the dark by itself until the owner, 27 Dec 2026: "nothing happening in foreground background".
// There are a tent with a lantern in it, pines on both shores, stars that turn and stand once more in the lake, mist, fireflies, and grass before it all.)
// It lights the place from three points in it, and as they change, all the shadows move.
/// The music as a level, of which the gaps between the notes are part (measured against two songs: of the voice the loudest few of its bands say
/// most, their mean very little, and a band held against its own last second less than the band itself). 0...1, and less in a quiet passage.
static float cfLevel(S s, int from, int to, float hard, float low, float wide) { float v = 0.0, reach = 0.42 + 0.68 * s.info.z; for (int k = from; k < to; k++) v += pow(max(0.0, s.bands[k]), hard); v = pow(v / float(to - from), 1.0 / hard) / reach; return clamp((v - low) / wide, 0.0, 1.1) * mix(0.55, 1.0, smoothstep(0.05, 0.7, s.info.z)); }
static float cfBass(S s) { return cfLevel(s, 6, 19, 2.0, 0.40, 0.40); }
static float cfVoice(S s) { return cfLevel(s, 21, 45, 12.0, 0.54, 0.32); }
static float cfHats(S s) { return cfLevel(s, 56, 63, 6.0, 0.32, 0.45); }
/// One note's own: band `x` with its neighbours.
static float cfNote(S s, float x) { int k = int(clamp(x, 0.0, 1.0) * 60.0); return cfLevel(s, k, k + 4, 4.0, 0.36, 0.48); }
constant float cfF = 1.65, cfHorizon = 0.0, cfFar = 2.8, cfSide = 0.17, cfFoot = -0.335, cfNear = 1.435, cfBrink = -0.20;   // as in camp.py; where the flames stand in the picture, and how much nearer that is than they were first drawn
struct CfView { float2 mid; float near; };
static CfView cfView(U u) { float shape = u.size.x / u.size.y; CfView v; v.near = clamp(shape / 2.30, 1.0, 1.12) * mix(0.76, 1.0, smoothstep(0.55, 1.15, shape)); v.mid = float2(0.17 * smoothstep(1.55, 0.70, shape), max(0.0, 0.5 / v.near - 0.5)); return v; }
static float2 cfPoint(float4 position, U u) { CfView v = cfView(u); return at2(position, u) / v.near + v.mid; }
static float4 cfPlace(float2 p, U u) { CfView v = cfView(u); p = (p - v.mid) * v.near; return float4(p.x * 2.0 * u.size.y / u.size.x, p.y * 2.0, 0.0, 1.0); }
static float2 cfAt(float2 p) { return float2(0.5 + p.x / 2.37037, 0.5 - p.y); }
constexpr sampler cfPic(filter::linear, mip_filter::linear, address::clamp_to_edge), cfWide(filter::linear, mip_filter::linear, s_address::mirrored_repeat, t_address::clamp_to_edge);   // (a very wide screen has the wood once more at its sides)
static float cfKick(S s) { float g = 0.0; for (int k = 0; k < 2; k++) if (s.hits[k].y > 0.0) g = max(g, s.hits[k].y * exp(-s.hits[k].x * 4.5)); return g; }
/// How high tongue `k` of seven stands (1: as it was worked out).
static float cfTongue(int k, U u, S s) {
    float f = float(k), x = 0.05 + 0.115 * f, middle = 1.0 - 0.055 * (f - 3.0) * (f - 3.0), v = cfNote(s, x), t = u.time, idle = 1.35 * smoothstep(0.22, 0.80, 0.72 * noise1(float2(t * 0.50 + f * 0.10, 3.7)) + 0.28 * noise1(float2(t * 0.9, f * 5.1)));   // (left alone, it draws breath every few seconds)
   
    v = mix(v, idle, s.state.y); return middle * (0.40 + 0.20 * s.info.z + 0.26 * mix(cfBass(s), idle * 0.8, s.state.y) + 0.52 * v + 0.16 * cfKick(s));
}
/// The light it gives from its left, its right and its top.
static float3 cfLight(U u, S s) { float h[7], t = u.time; for (int k = 0; k < 7; k++) h[k] = cfTongue(k, u, s); float3 l = float3((h[0] + h[1] + h[2]) / 3.0, (h[4] + h[5] + h[6]) / 3.0, (h[2] + h[3] + h[4]) / 3.0); l = l * l * 1.15; l.z = max(0.0, l.z - 0.12) * 1.15; return l * (0.86 + 0.28 * float3(noise1(float2(t * 6.1, 1.0)), noise1(float2(t * 5.3, 5.0)), noise1(float2(t * 4.7, 9.0)))); }
/// Fire is the colour of glowing soot; what is thrown into this one lends it the cover's colours, most where it is coolest. (Only the pure ones.) A flame that
/// stands `alone` at the side never gets to yellow: its hottest parts were cream there, and with the dark behind them a pale lump hung beside the fire.
static float3 cfInk(Stops stops, float hue, float heat, float alone) {
    float glow = mix(heat, min(heat, 0.24 + 0.12 * heat), alone);
    float3 soot = glow < 0.35 ? mix(float3(0.55, 0.05, 0.004), float3(1.0, 0.20, 0.018), glow / 0.35) : glow < 0.75 ? mix(float3(1.0, 0.20, 0.018), float3(1.0, 0.48, 0.10), (glow - 0.35) / 0.40) : mix(float3(1.0, 0.48, 0.10), float3(1.0, 0.72, 0.32), min(1.0, (glow - 0.75) / 0.5));
    float3 own = vivid(album(stops, hue, 0.50 + 0.26 * min(1.0, heat))); float most = max3(own.r, own.g, own.b), pure = 1.0 - min3(own.r, own.g, own.b) / max(most, 1e-4); return mix(soot, own, mix(0.60, 0.06, smoothstep(0.10, 0.85, heat)) * smoothstep(0.60, 0.90, pure));
}
/// The windows on the other shore: where, how bright, how big. Two by two or alone, low at the water or a little up the slope.
constant float4 cfHomes[6] = { float4(-0.0835, 0.0015, 0.80, 0.0019), float4(-0.0755, 0.0030, 0.30, 0.0012), float4(-0.0210, 0.0105, 0.22, 0.0011), float4(0.3395, 0.0010, 1.00, 0.0021), float4(0.3485, 0.0022, 0.42, 0.0014), float4(0.4030, 0.0080, 0.26, 0.0012) };
/// The night above: a band of the milky way, stars that burn and flicker, all turning slowly about a point out of the picture; thin cloud that goes by before them; now and then one falls.
static float3 cfSky(float2 p, U u, Stops stops, bool lake) {
    float t = u.time, a = t * 0.0011; float2 q = turn2(p - float2(-0.35, 0.95), a); float3 c = 0.0; float band = exp(-pow((q.x * 0.72 + q.y * 0.55 + 0.34) * 3.1, 2.0)), dust = band > 0.02 ? layers<4>(q * 5.0 + 3.0) : 0.0; c += quiet(mix(album(stops, 2.0, 0.62), album(stops, 3.0, 0.70), dust), 0.55) * band * smoothstep(0.30, 0.85, dust) * 0.115; c += mix(quiet(mix(album(stops, 3.0, 0.46), album(stops, 2.0, 0.60), smoothstep(0.42, 0.02, p.y)), 0.7), float3(0.20, 0.34, 0.62), 0.50) * (0.012 + 0.052 * smoothstep(0.36, 0.0, p.y));
    // (Few bright ones, many that are hardly there, and more of them in one place than in another. The lake has none: it mirrors the ridge there.)
    if (!lake) for (int k = 0; k < 3; k++) { float many = k == 0 ? 74.0 : k == 1 ? 41.0 : 15.0; float2 g = q * many, n = floor(g), f = fract(g) - 0.5; float2 h = hash2(n + float(k) * 71.0); float there = step((k == 0 ? 0.62 : k == 1 ? 0.70 : 0.72) - 0.42 * band - (k < 2 ? 0.55 * (noise1(n * 0.17 + 9.0) - 0.45) : 0.0), h.x); if (there < 0.5) continue; float own = hash1(n + 5.0 + float(k)), big = own * own * own; float2 d = f - (hash2(n + 19.0) - 0.5) * 0.86;
        float near = smoothstep((k == 2 ? 1.5 + 1.5 * big : 1.35) * max(many / tall(u), many / 1700.0), 0.0, length(d)); c += mix(mix(float3(1.0, 0.86, 0.70), float3(0.74, 0.86, 1.0), smoothstep(0.1, 0.5, h.y)), album(stops, floor(own * 5.0), 0.88), 0.25) * near * (k == 0 ? 0.05 + 0.13 * own : k == 1 ? 0.12 + 0.45 * big : 0.32 + 0.90 * big) * (0.72 + 0.28 * sin(t * (1.2 + 3.0 * own) + own * 60.0)); }
    float cloud = smoothstep(0.46, 0.80, layers<3>(float2(p.x * 1.3 - t * 0.012, p.y * 4.5 + 0.3 * sin(p.x * 1.7 + t * 0.02))) * 1.06); c *= 1.0 - 0.80 * cloud; c += quiet(album(stops, 3.0, 0.40), 0.5) * cloud * 0.012;
    // One that falls, every quarter of a minute or so.
    float n = floor(t / 13.0), age = fract(t / 13.0) * 13.0 - 1.0; if (!lake && age > 0.0 && age < 0.9) { float2 h = hash2(float2(n, 8.0)), from = float2(-0.75 + 1.3 * h.x, 0.46 - 0.10 * h.y), way = normalize(float2(h.y > 0.5 ? 1.0 : -1.0, -0.42)); float2 d = p - from - way * age * 0.62; float along = dot(d, -way), off = abs(dot(d, float2(-way.y, way.x))); c += float3(0.9, 0.95, 1.0) * smoothstep(0.0016, 0.0002, off) * smoothstep(-0.002, 0.004, along) * smoothstep(0.16, 0.0, along) * smoothstep(0.9, 0.55, age) * 0.75; }
    return c * smoothstep(-0.02, 0.10, p.y);
}
fragment half4 wlCampfireBackground(WLSceneVertex in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> fire [[texture(0)]], texture2d<float> rest [[texture(1)]], texture2d<float> life [[texture(3)]]) {
    float2 p = cfPoint(in.position, u), at = cfAt(p); gradient2d wide_ = gradient2d(dfdx(at), dfdy(at)); float3 more = life.sample(cfWide, at).rgb;
    // (`life`'s blue is the open sky and the open water, and under the lake the grass; where grass and water meet, the grass is in `rest`'s blue. When all three were
    // steps of one picture, the soft edge from water to tree went through the grass's step, and a line was drawn round the pines.)
    float lawn = p.y < 0.0 ? (p.y > cfBrink ? rest : life).sample(cfWide, at, level(2.2)).b : 0.0, grass = smoothstep(0.35, 0.90, lawn); if (grass > 0.0) { float t_ = u.time, near = smoothstep(-0.16, -0.50, p.y); at.x += grass * (0.0006 + 0.0022 * near) * (1.6 * (noise1(float2(p.x * 1.6 - t_ * 0.55, p.y * 3.0)) - 0.45) + 1.1 * (noise1(float2(p.x * 17.0 - t_ * 1.1, p.y * 9.0 + 5.0)) - 0.5) + 0.25 * sin(t_ * 2.1 + p.x * 30.0)); more.rg = life.sample(cfWide, at, wide_).rg; }
    more.rg *= more.rg; float3 v = fire.sample(cfWide, at, wide_).rgb, w = rest.sample(cfWide, at, wide_).rgb; v = mix(v * v * v, v * v * 0.62 * float3(1.0), grass);   // (the last of these for the eye, which is used to the fire)
    w.rg *= w.rg; float3 l = cfLight(u, s); float t = u.time;
    float3 warm = mix(float3(1.0, 0.180, 0.004), vivid(album(stops, 1.0, 0.68)), 0.025), dusk = mix(quiet(mix(album(stops, 2.0, 0.60), album(stops, 3.0, 0.34), smoothstep(0.05, 0.50, p.y)), 0.75), float3(0.10, 0.22, 0.50), 0.62);
    float3 c = warm * mix(float3(1.0), float3(0.80, 1.42, 1.0), grass) * (v.r * l.x + v.g * l.y + v.b * l.z * 0.9) * 0.60 + dusk * w.r * (0.030 + 0.070 * w.r);
    // (At the picture's edges it is night.)
    { float2 d = (p - float2(cfSide, cfFoot)) * float2(1.0, p.y < cfFoot ? 1.9 : 1.0); float dark = smoothstep(1.12, 0.22, length(d)); c = mix(dusk * w.r * (0.030 + 0.070 * w.r), c, dark); }
    // The lantern in the tent, that swings a little and brightens with the chords; the moon on everything, and between it all the sky and the lake.
    { float swing = 0.86 + 0.10 * noise1(float2(t * 1.7, 3.0)) + 0.05 * sin(t * 0.9), lamp = mix(0.62 + 0.85 * s.pad + 0.35 * cfVoice(s), 0.85 + 0.20 * sin(t * 0.5), s.state.y) * swing; float3 oil = mix(float3(1.0, 0.29, 0.0), vivid(album(stops, 0.6, 0.76)), 0.03); c += oil * more.r * (0.20 + 0.80 * more.r) * lamp;
      float3 moon = mix(quiet(mix(album(stops, 3.0, 0.70), album(stops, 2.0, 0.72), 0.4), 0.55), float3(0.42, 0.58, 0.95), 0.55); c += moon * mix(float3(1.0), float3(0.62, 1.05, 0.80), grass) * (sqrt(more.g) * 0.018 + more.g * 0.060);
      // (The pines: the fire hardly reaches them, but the eye, used to the dark there, sees that it does.)
      { float wood = smoothstep(0.30, 0.62, abs(p.x - 0.02)) * smoothstep(-0.16, 0.02, p.y) * (1.0 - max(more.b, grass)); if (wood > 0.0) { float3 f = pow(v, float3(2.0 / 3.0)); c += warm * dot(f, l) * 0.24 * wood; } } float clear = p.y > cfBrink + 0.02 ? smoothstep(0.02, 0.98, more.b) : 0.0, lake = clear * smoothstep(0.004, -0.004, p.y), open = clear - lake; if (open > 0.004) c += cfSky(p, u, stops, false) * open;
      if (lake > 0.004) { float2 m = float2(p.x + 0.004 * sin(p.y * 520.0 + t * 1.1) + 0.0025 * sin(p.y * 1130.0 - t * 1.9), -p.y * 1.25); float rip = 0.55 + 0.9 * noise1(float2(p.x * 11.0 + t * 0.13, p.y * 260.0)); c += (cfSky(m, u, stops, true) * 0.42 * rip + oil * lamp * 0.050 * exp(-pow((p.x + 0.42) * 5.0, 2.0)) * rip) * lake; }
      // Somebody is at home on the other shore: windows, and their light in the water, drawn out and broken by the ripples.
      if (p.y > -0.125 && p.y < 0.030 && p.x > -0.14 && p.x < 0.46) for (int k = 0; k < 6; k++) { float4 home = cfHomes[k]; float f = float(k), own = hash1(float2(f, 41.0)); float2 from = home.xy; float2 d = p - from; float lit_ = home.z * (0.86 + 0.14 * sin(t * (0.7 + own) + f * 2.0)), black = 1.0 - open; c += float3(1.0, 0.60, 0.26) * lit_ * black * (smoothstep(home.w + 0.0008, home.w * 0.4, length(d)) * 0.85 + 0.010 / (1.0 + dot(d, d) * 26000.0));
        float down = -0.006 - p.y; if (down > 0.0) c += float3(1.0, 0.55, 0.22) * lit_ * lake * 0.30 * exp(-down * 30.0) * exp(-pow((p.x - from.x + 0.0035 * (noise1(float2(p.y * 210.0 + t * 0.7, f * 9.0)) - 0.5)) / (0.0024 + 0.050 * down), 2.0)) * smoothstep(0.25, 0.75, noise1(float2(p.x * 26.0 + f * 5.0, p.y * 330.0 + t * 0.9))); } }
    // Behind it the black water has the evening on it, and next to the fire a little of the fire: a thin strip, broken by the ripples it was rendered with.
    { float shore = smoothstep(-0.026, -0.038, p.y) * smoothstep(-0.098, -0.060, p.y) * (p.y > cfBrink + 0.02 ? smoothstep(0.02, 0.98, more.b) : 0.0), aside = (p.x - cfSide) / (0.20 + 1.6 * max(0.0, -0.026 - p.y)); if (shore > 0.0) { float row = p.y * 330.0 + 0.8 * sin(p.x * 9.0 + t * 0.4), broken = smoothstep(0.40, 0.78, 0.6 * noise1(float2(p.x * 7.0 + t * 0.10, row)) + 0.4 * noise1(float2(p.x * 21.0 - t * 0.17, row * 2.3 + 9.0))); float wet = rest.sample(cfWide, at + float2(0.0016 * sin(p.y * 700.0 + t * 1.3), 0.0)).r; wet *= wet; c += warm * wet * shore * broken * smoothstep(0.075, 0.125, abs(p.x - cfSide)) * exp(-aside * aside) * (l.x + l.y + l.z) * 0.16; } }
    // The embers breathe with the voice, here and there sooner than elsewhere.
    float air = noise1(p * float2(22.0, 30.0) + float2(t * 0.35, -t * 0.5)), sung = mix(cfVoice(s), 0.45 + 0.3 * sin(t * 0.8), s.state.y), glow = w.g * (0.10 + 3.6 * sung * (0.45 + 1.1 * air)); c += mix(mix(float3(0.85, 0.016, 0.001), float3(1.0, 0.085, 0.004), smoothstep(0.02, 0.45, glow)), float3(1.0, 0.19, 0.014), smoothstep(1.2, 4.6, glow)) * glow / (0.55 + 0.45 * glow) * 1.05;
    return finish(c, in.position, u);
}
struct CfFlame { float4 position [[position]]; float2 q; float when [[flat]], high [[flat]], hue [[flat]], dim [[flat]], tall [[flat]], lick [[flat]]; float loud; };
/// Where it comes out between the logs: the sparks are born there. z: before the logs that lie at the front; w: whose note it has.
constant float4 cfGaps[5] = { float4(0.038, -0.306, 0, 0), float4(0.122, -0.332, 1, 2), float4(0.234, -0.330, 1, 4), float4(0.158, -0.283, 1, 3), float4(0.292, -0.283, 0, 6) };
/// How much of what burns is behind something: in `rest`'s blue the stones before the fire are 1, the logs before it a half.
static float cfHidden(texture2d<float> rest, float2 p, float only) { float b = p.y < -0.212 ? rest.sample(cfPic, cfAt(p), level(0.0)).b : 0.0; return only > 0.5 ? smoothstep(0.55, 0.92, b) : smoothstep(0.10, 0.42, b); }
/// The upper edge of the wood that burns, from x = -0.04 on, a value every 0.02: the logs at the back (x), those at the front and the gaps between them (y). The flames stand on it.
constant float2 cfWood[22] = { float2(-0.292, -0.329), float2(-0.289, -0.323), float2(-0.284, -0.318), float2(-0.277, -0.312), float2(-0.270, -0.307), float2(-0.263, -0.301), float2(-0.256, -0.295), float2(-0.249, -0.289), float2(-0.243, -0.282), float2(-0.237, -0.276), float2(-0.234, -0.272), float2(-0.231, -0.284), float2(-0.228, -0.286), float2(-0.234, -0.288), float2(-0.246, -0.288), float2(-0.255, -0.285), float2(-0.260, -0.289), float2(-0.265, -0.300), float2(-0.270, -0.309), float2(-0.274, -0.318), float2(-0.276, -0.327), float2(-0.277, -0.336) };
static float2 cfEdge(float x) { float at = clamp((x + 0.04) * 50.0, 0.0, 20.99); int i = int(at); return mix(cfWood[i], cfWood[i + 1], fract(at)); }
/// The low flames at the front: where, how wide, how tall, whose note.
constant float4 cfLicks[4] = { float4(0.072, 0.135, 0.85, 1), float4(0.132, 0.150, 1.10, 2), float4(0.205, 0.140, 0.95, 4), float4(0.262, 0.150, 1.05, 5) };
vertex CfFlame wlCampfireFlame(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], S s [[buffer(3)]]) {
    // The outer ones behind, the middle one last; then the low ones at the front.
    const int order[7] = { 0, 6, 1, 5, 2, 4, 3 }; float2 c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : 0.0, v == 2 || v == 4 || v == 5 ? 1.0 : 0.0); CfFlame o; o.q = c; o.loud = 0.0;
    if (n >= 7) { float4 l = cfLicks[n - 7]; float own = hash1(float2(float(n), 4.0)), h = cfTongue(int(l.w), u, s), t = u.time * 0.80 + s.info.w * 0.20, up = noise1(float2(u.time * (0.9 + 0.6 * own) + own * 50.0, own * 9.0)); o.tall = (0.15 + 0.20 * h) * l.z * (0.60 + 0.80 * up); o.when = t * 30.0 + own * 96.0; o.high = h; o.hue = 1.9 + 0.7 * own; o.dim = 0.85; o.lick = 1.0; if (n % 2 == 1) o.q.x = 1.0 - o.q.x; o.position = cfPlace(float2(l.x + 0.006 * sin(t * 1.1 + own * 40.0) + (c.x - 0.5) * l.y * (0.90 + 0.25 * h) + (0.03 * own - 0.015) * c.y * c.y, cfEdge(l.x).y + (c.y - 0.16) * o.tall), u); return o; }
    int k = order[n]; float f = float(k), h = cfTongue(k, u, s), t = u.time * 0.72 + s.info.w * 0.28; const float unit = cfF / cfFar;
    float wide = 0.56 * unit * (0.58 + 0.22 * hash1(float2(f, 2.0))) * (0.78 + 0.34 * h), high = 1.30 * unit * h; float x = cfSide + (f - 3.0) * 0.040 + 0.004 * sin(t * 1.3 + f), y = cfFoot + 0.018 + 0.015 * cos((f - 3.0) * 0.6) + 0.012 * hash1(float2(f, 5.0));
    o.tall = high; o.lick = 0.0; if (n % 2 == 1) o.q.x = 1.0 - o.q.x; o.when = t * 30.0 + f * 37.7; o.high = h; o.hue = f * 0.72 + 0.1; o.dim = 0.62 + 0.25 * hash1(float2(f, 8.0)); float lean = 0.020 * sin(u.flow * 0.31) + 0.012 * sin(t * 0.9 + f) + 0.075 * s.state.y * (noise1(float2(u.time * 0.33, 21.0)) - 0.5) - 0.012 * (f - 3.0) * 0.9; o.position = cfPlace(float2(x + (c.x - 0.5) * wide + lean * c.y * c.y * h, y + (c.y - 0.04) * high), u); return o;
}
static float3 cfFrame(texture2d<float> flame, float2 q, float k) { k = k - 96.0 * floor(k / 96.0); int n = int(k) % 96; float2 cell = float2(float(n % 16), float(n / 16)), a = clamp(float2(q.x * 128.0, (1.0 - q.y) * 256.0), float2(0.75), float2(127.25, 255.25)); return flame.sample(cfPic, (cell * float2(128.0, 256.0) + a) / float2(2048.0, 1536.0), level(0.0)).rgb; }
fragment half4 wlCampfireFlameFragment(CfFlame in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], texture2d<float> rest [[texture(1)]], texture2d<float> flame [[texture(2)]]) {
    float t = u.time;
    // It stands on the logs at the back: its outline there wavers and climbs with it, and one sees through it only in the lowest finger's breadth.
    float2 p = cfPoint(in.position, u); float2 wood = cfEdge(p.x); bool front = in.lick > 0.5; float above = p.y - (front ? wood.y : wood.x) + 0.026; if (above < 0.066) above -= min(1.0, (0.066 - above) * 60.0) * (0.026 * noise1(float2(p.x * 31.0 + in.hue * 9.0, p.y * 14.0 - t * 1.6)) + 0.010 * noise1(float2(p.x * 90.0, p.y * 40.0 - t * 3.0 + in.hue))); if (above <= 0.0) return half4(0.0h); float sides = !front && above < 0.16 ? smoothstep(-0.004, 0.026, p.x + 0.35 * above) * smoothstep(0.372, 0.335, p.x - 0.35 * above) : 1.0; if (sides <= 0.0) return half4(0.0h);     // (no wood burns beyond the logs' ends)
    float2 q = in.q; q.x += (noise1(float2(q.x * 9.0, q.y * 11.0 - t * 5.0)) - 0.5) * 0.030 * smoothstep(0.05, 0.5, q.y);
    // The gas was let in through four flat burners. They are not shown: down there it is the gas from a little higher up, where it already curls.
    float low = smoothstep(0.36, 0.20, q.y); if (low > 0.0) q.x += low * 0.10 * (noise1(float2(p.x * 24.0 + in.hue * 3.0, p.y * 19.0 - t * 2.2)) - 0.5); if (q.x <= 0.0 || q.x >= 1.0) return half4(0.0h); q = clamp(q, 0.0, 1.0);
    float f = fract(in.when), k = floor(in.when); float3 v = float3(0.0); if (low < 1.0) v = mix(cfFrame(flame, q, k), cfFrame(flame, q, k + 1.0), f); if (low > 0.0) { float2 w = float2(q.x, q.y + 0.20); float3 slab = low < 1.0 ? v : cfFrame(flame, q, k); v = mix(v, max(mix(cfFrame(flame, w, k), cfFrame(flame, w, k + 1.0), f) * 1.05, slab * (0.20 + 0.66 * noise1(float2(p.x * 40.0 + in.hue * 4.0, p.y * 16.0 - t * 3.0)))), low); } v *= v; if (v.r + v.g < 0.0004) return half4(0.0h);
    float edge = smoothstep(0.0, 0.10, q.x) * smoothstep(1.0, 0.90, q.x) * smoothstep(1.0, 0.90, in.q.y) * smoothstep(0.0, 0.026, above) * sides;
    float skin = v.r, core = v.g, e = (skin * 1.15 + core * 0.30) * edge * (front ? 1.25 : 1.0); if (e < 0.008) return half4(0.0h); e = e * e * 1.5 / (0.35 + e); if (front) e = 1.30 * e / (0.44 + 0.90 * e); float heat = clamp(0.95 * e + 0.22 * (1.0 - q.y) - 0.05, 0.0, 1.4); float hue = in.hue * 0.35 + 3.2 * noise1(float2(in.q.x * 2.2 + in.hue * 3.0, q.y * 2.6 - t * 1.4)); float3 c = cfInk(stops, hue, front ? max(heat, 0.85) : heat, front ? 0.88 : max(smoothstep(0.1, 1.1, abs(in.hue - 2.26)), 0.75 * smoothstep(0.12, 0.55, q.y))) * e * (1.15 + 1.5 * smoothstep(0.55, 1.5, e)) * in.dim; if (front) c *= mix(float3(1.45, 0.40, 0.12), float3(1.12), smoothstep(0.35, 1.30, e));     // (thin, it is red: yellow would lie on the dark wood like dust)
    // What stands before it: the nearest stones, and the logs at the front.
    float there = 1.0 - cfHidden(rest, p, in.lick); half4 o = finish(c * there, in.position, u); return half4(o.rgb, half(min(0.80 + 0.12 * smoothstep(0.12, 0.02, above), e * (front ? 0.70 : 0.95)) * there));
}
// Smoke, lit from under it.
struct CfSmoke { float4 position [[position]]; float2 p; };
vertex CfSmoke wlCampfireSmoke(uint v [[vertex_id]], U u [[buffer(0)]]) { float2 c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : 0.0); CfSmoke o; o.p = float2(cfSide + c.x * mix(0.33, 0.46, c.y), 0.02 + c.y * 0.60); o.position = cfPlace(float2(cfSide + (o.p.x - cfSide) * cfNear * 0.85, cfFoot + (o.p.y + 0.262) * 1.12), u); return o; }
fragment half4 wlCampfireSmokeFragment(CfSmoke in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    float t = u.time * 0.5 + s.info.w * 0.3, y = in.p.y + 0.08, x = in.p.x - cfSide - 0.10 * y * sin(u.flow * 0.17) - 0.05 * y * y; float2 q = float2(x * (7.5 - 5.0 * min(1.0, y)), y * 4.2 - t * 0.62); q += 0.55 * float2(noise1(q * 1.3 + float2(0.0, -t * 0.3)) - 0.5, noise1(q * 1.3 + 7.0) - 0.5);
    float body = exp(-pow(x / (0.075 + 0.26 * y), 2.0)), a = smoothstep(0.40, 0.82, layers<5>(q)) * body * smoothstep(0.10, 0.34, y) * smoothstep(0.70, 0.38, y); float3 l = cfLight(u, s); float from = exp(-max(0.0, y - 0.18) * 5.0) * (l.x + l.y + l.z) * 0.4;
    float3 c = mix(float3(1.0, 0.36, 0.10), album(stops, 1.0, 0.66), 0.4) * from * 0.30 + album(stops, 2.0, 0.40) * 0.018; a *= 0.50; half4 o = finish(c, in.position, u); return half4(o.rgb * half(a), half(a));
}
// Sparks: a few all the time, more with every kick; a snare cracks one of the logs. They are born in the gaps between the logs, where the flame outshines them; the hot air takes
// them up inside it, faster and faster, and swerves; only over the flames does one see them singly, going from yellow through orange to a dull red, thinner and dimmer, and out.
// A crack throws a few aside in a low arc: they land on the bare ground outside the stones and go out there. (Before, they were grains as fat as rice, some pink, laid flat over
// stones and logs: "sparks at the bottom of campfire just look layered on", the owner, 28 Dec 2026.)
struct CfSpark { float4 position [[position]]; float2 q; float3 ink [[flat]]; float2 kind [[flat]]; };     // kind: what may hide it (0 stones and logs, 2 nothing: it is before them), lying on the ground
vertex CfSpark wlCampfireSpark(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    CfSpark o; o.position = float4(-9, -9, 0, 1); o.q = 0; o.ink = 0; o.kind = 0; float2 h = hash2(float2(float(n) * 1.7, 3.0)), k = hash2(h * 91.0 + 1.0); float age, seed, force = 0.7, life = 0.85 + 1.25 * h.x * h.x; bool crack = n >= 144;
    if (n < 36) { float turn_ = u.time * (0.75 + 0.4 * k.x) / (life * 1.9) + h.y; seed = floor(turn_); age = fract(turn_) * life * 1.9; }
    else { float4 e = s.hits[crack ? 8 + (n - 144) / 14 : (n - 36) / 36]; if (e.y <= 0.0 || k.y > (crack ? 0.08 + 0.34 * e.y : 0.22 + 0.62 * e.y)) return o; age = e.x - (crack ? 0.13 : 0.16) * fract(k.x * 7.0); seed = e.w * 57.0; force = 0.70 + 0.45 * e.y; }
    if (age < 0.0) return o; float2 r = hash2(h * 37.0 + seed * 1.31), g = hash2(r * 71.0 + 2.0); float2 a, b; float cool, thin = 0.35 + 0.65 * g.y * g.y, seen; const float back = 0.024;
    if (crack) {
        // In metres, about the fire: thrown from between the logs, down again after `fly` seconds.
        float side = g.x < 0.5 ? -1.0 : 1.0, turn_ = -1.05 + 1.15 * r.x, fly = 0.26 + 0.20 * k.x, far = 0.84 + 0.42 * h.x * r.y, rest_ = 0.10 + 0.30 * g.y; life = fly + rest_; if (age > life) return o; float3 from = float3(0.2885 + 0.16 * (r.y - 0.5), cfFar, 0.13), to = float3(0.2885 + side * far * cos(turn_), cfFar + far * sin(turn_), 0.006);
        float x = min(1.0, age / fly), z = min(1.0, max(0.0, age - back) / fly); float3 A = mix(from, to, x), B = mix(from, to, z); float up = 1.225 * fly * fly * 4.0; A.z += up * x * (1.0 - x); B.z += up * z * (1.0 - z); a = cfF * float2(A.x, A.z - 0.56) / A.y; b = cfF * float2(B.x, B.z - 0.56) / B.y;
        cool = 0.25 + 0.75 * age / life; seen = smoothstep(0.05, 0.14, age) * (1.0 - smoothstep(0.55, 1.0, age / life)); o.kind = float2(A.y < cfFar - 0.48 ? 2.0 : 0.0, step(fly, age));
    } else {
        if (age > life) return o; float4 gap = cfGaps[int(r.x * 4.999)]; float2 from = gap.xy + float2(0.030 * (r.y - 0.5), 0.014 * g.x); float high = (0.34 + 0.62 * k.x) * force * (0.8 + 0.5 * h.y), wind = 0.030 * sin(u.flow * 0.31);
        #define CF_AT(T) ({ float x_ = clamp((T) / life, 0.0, 1.0), s_ = x_ * sqrt(x_) * (1.85 - 0.85 * x_); float2(mix(from.x, cfSide, 0.45 * smoothstep(0.0, 0.40, s_)) + s_ * (wind * s_ + 0.13 * (g.x - 0.5) + 0.17 * (noise1(float2((T) * 2.1 + r.x * 40.0, r.y * 9.0)) - 0.5)) + 0.011 * smoothstep(0.1, 0.5, s_) * sin((T) * (7.0 + 6.0 * r.y) + r.x * 30.0), from.y + high * s_); })
        a = CF_AT(age); b = CF_AT(age - back); cool = age / life; int near = int(clamp((a.x - cfSide) / 0.040 + 3.5, 0.0, 6.99)); float top = cfFoot + 0.58 * cfTongue(near, u, s) * smoothstep(0.24, 0.10, abs(a.x - cfSide)); seen = mix(0.10, 1.0, smoothstep(top - 0.16, top + 0.05, a.y)) * smoothstep(0.0, 0.10, cool) * smoothstep(1.0, 0.80, cool);
    }
    float2 d = a - b; float far = length(d); d = far > 1e-5 ? d / far : float2(0, 1); far = min(far, 0.030); bool lies = o.kind.y > 0.5; float w = max((0.00052 + 0.00060 * thin) * (1.0 - 0.45 * cool), 0.62 / tall(u)); float2 half_ = lies ? float2(0.011) : float2(w * 1.5, far * 0.5 + w * 1.5), c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : -1.0);
    float2 p = (lies ? a : a - d * far * 0.5) + d * c.y * half_.y + float2(-d.y, d.x) * c.x * half_.x; o.q = c;
    o.ink = mix(mix(float3(1.0, 0.70, 0.30), float3(1.0, 0.30, 0.035), smoothstep(0.0, 0.45, cool)), float3(0.62, 0.050, 0.005), smoothstep(0.45, 1.0, cool)) * (5.2 * (1.0 - 0.80 * cool)) * (0.25 + 0.75 * thin) * (0.78 + 0.22 * sin(age * 37.0 + r.y * 30.0)) * seen; o.position = cfPlace(p, u); return o;
}
fragment half4 wlCampfireSparkFragment(CfSpark in [[stage_in]], U u [[buffer(0)]], texture2d<float> rest [[texture(1)]]) {
    float a, head = 0.5 + 0.5 * in.q.y; if (in.kind.y > 0.5) { float r = length(in.q * float2(1.0, 1.7)); a = smoothstep(0.17, 0.05, r) + 0.05 * exp(-r * r * 9.0) * smoothstep(1.0, 0.7, r); }     // (it lights the earth it lies on)
    else a = smoothstep(1.0, 0.10, abs(in.q.x) / (0.45 + 0.55 * head)) * smoothstep(0.0, 0.40, head) * smoothstep(1.0, 0.84, head) * (0.35 + 0.65 * head);
    if (in.kind.x < 1.0) a *= 1.0 - cfHidden(rest, cfPoint(in.position, u), 0.0); half4 o = finish(in.ink * a, in.position, u); return half4(o.rgb, 0.0h);
}
/// Mist that lies on the lake and comes in between the pines, lit a little by the fire.
struct CfAir { float4 position [[position]]; };
vertex CfAir wlCampfireMist(uint v [[vertex_id]], U u [[buffer(0)]]) { float2 c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : 0.0); CfAir o; o.position = cfPlace(float2(c.x * 1.7, -0.13 + c.y * 0.30), u); return o; }
fragment half4 wlCampfireMistFragment(CfAir in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> life [[texture(3)]]) {
    float2 p = cfPoint(in.position, u); float t = u.time, open = smoothstep(0.60, 0.96, life.sample(cfWide, cfAt(p), level(2.0)).b); float2 q = float2(p.x * 2.3 - t * 0.026, p.y * 11.0 + 0.3 * sin(p.x * 2.6 + t * 0.05)); float band = smoothstep(-0.12, -0.03, p.y) * smoothstep(0.17, 0.02, p.y); if (band * (0.20 + 0.72 * open) < 0.01) discard_fragment(); float a = layers<3>(q + 0.8 * noise1(q * 0.6 + float2(t * 0.02, 4.0)) * 0.75) * 1.06, thick = smoothstep(0.34, 0.76, a) * band * (0.20 + 0.72 * open); if (thick < 0.003) discard_fragment();
    float3 l = cfLight(u, s); float d = length((p - float2(cfSide, -0.05)) * float2(1.0, 1.6)); float3 c = quiet(mix(album(stops, 3.0, 0.58), album(stops, 2.0, 0.58), 0.5 + 0.5 * sin(p.x * 2.0)), 0.45) * 0.135 + mix(float3(1.0, 0.36, 0.10), album(stops, 1.0, 0.66), 0.3) * (l.x + l.y + l.z) * 0.050 * exp(-d * d * 5.5); half4 o = finish(c, in.position, u); return half4(o.rgb * half(thick), half(thick));
}
/// Fireflies over the grass: each wanders, and lights up for a second or two when it likes; with the high notes a few more of them.
struct CfFly { float4 position [[position]]; float2 q; float3 ink [[flat]]; };
vertex CfFly wlCampfireFly(uint v [[vertex_id]], uint n [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    float f = float(n), own = hash1(float2(f, 2.0)), t = u.time; float2 h = hash2(float2(f, 6.0)), home = float2((h.x - 0.5) * 1.9, -0.30 + 0.34 * h.y); float2 p = home + float2(0.055 * sin(t * (0.21 + 0.13 * own) + f) + 0.020 * sin(t * (0.9 + own) + f * 2.0), 0.030 * sin(t * (0.27 + 0.16 * own) + f * 1.7) + 0.012 * sin(t * 1.3 + f * 3.0));
    float beat = fract(t * (0.13 + 0.10 * own) + own * 9.0), on = smoothstep(0.0, 0.05, beat) * smoothstep(0.34, 0.12, beat); on = max(on, 0.9 * glint(s, own, 0.16)) * smoothstep(0.10, 0.26, abs(p.x - cfSide)); float2 c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : -1.0); float r = max(0.0016 + 0.0016 * h.y, 1.1 / tall(u)) * 4.5;
    CfFly o; o.position = cfPlace(p + c * r, u); o.q = c * 4.5; o.ink = mix(float3(0.72, 1.0, 0.24), vivid(album(stops, 1.0 + floor(own * 3.0), 0.82)), 0.45) * on; return o;
}
fragment half4 wlCampfireFlyFragment(CfFly in [[stage_in]], U u [[buffer(0)]]) { float r = length(in.q), a = smoothstep(1.2, 0.3, r) * 1.5 + 0.075 / (1.0 + 1.4 * r * r) * smoothstep(4.5, 2.0, r); half4 o = finish(in.ink * a, in.position, u); return half4(o.rgb, 0.0h); }
/// Grass close before you, out of focus (rendered with the rest and lit by the same fire and moon; before, drawn cones that looked like an aloe's leaves: "would be better if the grass wasnt bad").
/// It stands in the wind: the higher a blade reaches the further it goes, and gusts run through it from the left.
vertex CfAir wlCampfireFront(uint v [[vertex_id]], U u [[buffer(0)]]) { float2 c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : -1.0, v == 2 || v == 4 || v == 5 ? 1.0 : 0.0); CfAir o; o.position = cfPlace(float2(c.x * 1.9, mix(-0.505, -0.105, c.y)), u); return o; }
fragment half4 wlCampfireFrontFragment(CfAir in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]], texture2d<float> front [[texture(4)]]) {
    float2 p = cfPoint(in.position, u); float t = u.time, up = clamp((p.y + 0.5) / 0.26, 0.0, 1.2); up *= up; float gust = noise1(float2(p.x * 1.3 - t * 0.55, 3.0)) - 0.42, own = noise1(float2(p.x * 9.0 - t * 0.7, p.y * 2.0 + 8.0)) - 0.5;
    p.x -= up * (0.030 * gust + 0.010 * own + 0.0035 * sin(t * 1.9 + p.x * 14.0)); float2 at = cfAt(p); if (at.y < 0.605) discard_fragment(); float3 v = front.sample(cfWide, float2(at.x, (at.y - 0.6) / 0.4)).rgb; if (v.g < 0.004) discard_fragment(); v.rb *= v.rb;
    float3 l = cfLight(u, s); float3 warm = mix(float3(1.0, 0.250, 0.004), vivid(album(stops, 1.0, 0.68)), 0.03), moon = mix(quiet(album(stops, 3.0, 0.70), 0.5), float3(0.36, 0.60, 0.72), 0.65); float3 c = warm * v.r * (l.x + l.y + l.z) * 0.066 + moon * v.b * 0.030; half4 o = finish(c / max(v.g, 0.08), in.position, u); return half4(o.rgb * half(v.g), half(v.g));
}


// MARK: - Phone Box

// ------------------------------------------------------------- phone box
// An old glass phone box by a country road at night, in fog and rain; its door stands open and the receiver swings. Its tubes were
// shot in Blender apart from each other, the things they light (`BoxLamps`: the good one, the bad one, the night's own light)
// apart from the fog they light (`BoxFog`). The voice is the good tube, a kick makes the bad one stutter, the bass is how far the
// light comes through the fog. The water on the panes, the rain and the swinging receiver are drawn here, in that light. (The water
// is only water: "telephone doent need the drips to react to music", the owner, 27 Dec 2026. Every run of it was a note.)
constant float3 phoneEye = float3(-1.52, -6.5, 1.22), phoneTo = float3(-0.62, 0, 1.13), phoneHinge = float3(-0.445, 0.415, 0), phoneWay = float3(-0.89101, -0.45399, 0), phonePivot = float3(-0.1, 0.3, 1.2); constant float phoneLens = 0.46154, phoneWide = 0.8300;
constant float4 phoneReceiver = float4(0.56583, 0.47185, 0.01792, 0.21259);
constant float4 phoneRows = float4(0.41, 2.115, 0.42625, 0.022);     // the panes: from, to, how high each of the four, the bars between
static float2 phoneSeen(float3 p, float3 ahead, float3 side, float3 high) { float3 w = p - phoneEye; float z = dot(w, ahead) * 2.0 * phoneLens; return float2(0.5 + dot(w, side) / z, 0.5 - dot(w, high) / z * (16.0 / 9.0)); }
struct PhoneIn { float4 position [[position]]; float3 lamp [[flat]], bad [[flat]], air [[flat]], far [[flat]], night [[flat]]; float reach [[flat]], gust [[flat]], lean [[flat]], flare [[flat]]; float wets [[flat]]; float3 falls0 [[flat]], falls1 [[flat]], falls2 [[flat]]; };
static float phoneHit(S s, int from, float half_, float end) { float f = 0.0; for (int k = from; k < from + 4; k++) { float4 e = s.hits[k]; if (e.x > end) continue; f = max(f, e.y / max(0.3, smoothstep(0.0, 0.07, e.x)) * exp2(-e.x / half_) * (1.0 - smoothstep(end * 0.65, end, e.x))); } return f * (1.0 - s.state.y); }
/// How a worn tube takes a kick: full, a tremble or two in it, and out. (It went black twice in every kick: seven blinks a second in
/// a quick song, over a larger part of the picture than is safe for whoever is sensitive to them. `flash` comes thrice a second at most.)
static float phoneStutter(S s) {
    float f = 0.0; { float4 e = s.flash; if (e.x > 0.42) return 0.0; float x = e.x; float v = x < 0.10 ? 1.0 : mix(0.75, 0.0, smoothstep(0.22, 0.42, x)); v *= 1.0 - 0.16 * smoothstep(0.018, 0.0, abs(x - 0.125) - 0.012) - 0.12 * smoothstep(0.018, 0.0, abs(x - 0.205) - 0.010); f = max(f, e.y / max(0.3, smoothstep(0.0, 0.07, x)) * v); }
    return f * (1.0 - s.state.y);
}
/// A drop that falls from the roof's front edge, or (the third) from the open door's lower rail: where it is on the picture, and how
/// long a streak. Now one, now none, at no even time; most of the time there is none.
static float3 phoneFall(int k, float t) {
    float whole = 2.7 + 1.3 * float(k) + 1.9 * hash1(float2(float(k), 51.0)), g = t / whole + hash1(float2(float(k), 52.0)), turn_ = fmod(floor(g), 211.0); float2 h = hash2(float2(turn_, 53.0 + float(k))); float since = fract(g) * whole - 1.6 * hash1(float2(turn_, 57.0 + float(k))); if (h.y > 0.66 || since < 0.0) return float3(9.0);
    float3 p = k < 2 ? float3(mix(-0.50, 0.50, h.x), -0.518, 2.255) : phoneHinge + phoneWay * mix(0.12, 0.74, h.x) + float3(0.0, -0.02, 0.112); p.z -= 4.905 * since * since; if (p.z < 0.05) return float3(9.0);
    float3 ahead = normalize(phoneTo - phoneEye), side = normalize(cross(ahead, float3(0, 0, 1))); float2 at = phoneSeen(p, ahead, side, cross(side, ahead)); return float3(at, (0.006 + 9.81 * since * 0.014) * 0.275);
}
vertex PhoneIn wlPhoneVertex(uint v [[vertex_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    PhoneIn o; o.position = float4(float2(float((v << 1) & 2), float(v & 2)) * 2.0 - 1.0, 0.0, 1.0); float still = s.state.y, t = u.time;
    float3 a = album(stops, 0.0, 0.80), b = album(stops, 1.5, 0.62), c = album(stops, 3.0, 0.45); a /= max(0.35, max(a.x, max(a.y, a.z))); b /= max(0.35, max(b.x, max(b.y, b.z))); c /= max(0.35, max(c.x, max(c.y, c.z)));
    float sings = 0.0; for (int k = 0; k < 4; k++) sings += softStand(s, 0.33 + 0.10 * float(k)) / 4.0; float voice = min(1.2, 0.45 * sungNow(s) + 1.0 * sings), low = min(1.1, 0.35 * lowNow(s) + 0.95 * softStand(s, 0.12)), kick = phoneHit(s, 0, 0.13, 0.45);
    // With no song the tube hums on, sinks a little now and then, and catches itself.
    float hum = 0.78 + 0.13 * sin(t * 0.7) - 0.35 * smoothstep(0.80, 0.95, noise1(float2(t * 0.9, 3.0)));
    float dips = 0.0; { float4 e = s.flash; if (e.x < 0.5) dips = max(dips, e.y * smoothstep(0.085, 0.115, e.x) * (1.0 - smoothstep(0.15, 0.26, e.x))); } dips = min(0.25, dips * 0.3) * (1.0 - still);     // the good tube sags as the bad one goes out
    float level = mix((0.115 + 0.55 * voice + 0.75 * voice * voice) * (1.0 - 0.72 * dips) + 0.22 * kick, hum, still); o.lamp = mix(a, float3(1.0), 0.45) * level * 1.35; o.bad = mix(a, float3(1.0), 0.55) * phoneStutter(s) * 3.3; o.flare = kick;
    o.air = mix(a, float3(1.0), 0.26) * (mix((0.42 + 0.42 * voice) * (1.0 - 0.25 * dips), 1.05 * hum, still) + 0.45 * kick); o.far = b * (mix(0.16 + 0.07 * voice, 0.30, still) + 0.04 * kick); o.night = c;
    o.reach = mix(1.46 - 0.30 * low, 1.08 + 0.12 * sin(t * 0.47), still); o.gust = phoneHit(s, 8, 0.22, 0.9); o.wets = mix(0.45 + 1.5 * softStand(s, 0.80) + 0.5 * phoneHit(s, 16, 0.09, 0.3), 0.8, still); o.lean = 0.13 + 0.05 * sin(t * 0.23) + 0.55 * s.snare * (1.0 - still);
    o.falls0 = phoneFall(0, t); o.falls1 = phoneFall(1, t); o.falls2 = phoneFall(2, t); return o;
}
// The water on the panes. ("the water driping off of phonebox is unnatural", the owner, 28 Dec 2026: a drop to a column hung side by
// side on lit threads, and ran through the bars.) Each pane is its own. Beads stand on it, more and larger ones low down. Now and then
// one has grown too heavy: it lets go, runs a short way, crookedly, stops, takes in what stands in its way and goes on to the bar under
// it. Behind it is a film one hardly sees, which breaks up into small beads and is gone. By the clock, and never by the song.
struct PhoneWater { float2 n; float there, r, film; };       // where on the drop (-1 to 1), how much of it there is, how large, how much film
struct PhoneRun { float x, tau, whole, large, seed; float at[5], when[4], takes[4]; };
static PhoneRun phoneRun(float pane, float slot, float2 size, float t) {
    PhoneRun o; float own = pane * 7.0 + slot * 131.0, turn_; o.whole = mix(9.0, 19.0, hash1(float2(own, 1.0))); float g = t / o.whole + hash1(float2(own, 2.0)); turn_ = floor(g); o.tau = fract(g) * o.whole; o.seed = own + 17.0 * fmod(turn_, 97.0);
    float2 a = hash2(float2(o.seed, 3.0)), b = hash2(float2(o.seed, 4.0)); o.x = mix(0.045, size.x - 0.045, a.x); o.large = 0.0050 + 0.0032 * b.x; o.at[0] = mix(0.035, 0.60, a.y) * size.y; float4 way = 0.22 + float4(hash2(float2(o.seed, 5.0)), hash2(float2(o.seed, 6.0))), rest = float4(hash2(float2(o.seed, 7.0)), hash2(float2(o.seed, 8.0))); way *= (size.y + 0.02 - o.at[0]) / dot(way, 1.0);
    float when = 3.0 + 1.2 * b.y; for (int k = 0; k < 4; k++) { o.at[k + 1] = o.at[k] + way[k]; o.when[k] = when; o.takes[k] = 0.10 + way[k] / mix(0.13, 0.30, rest[(k + 1) % 4]); when += o.takes[k] + 0.06 + 1.5 * pow(rest[k], 3.0); } return o;
}
static float phonePath(PhoneRun o, float y) { return o.x + 0.013 * (noise1(float2(y * 19.0, o.seed)) - 0.5) + 0.0055 * (noise1(float2(y * 71.0, o.seed + 9.0)) - 0.5); }
/// How long ago it came by at `y` (under 0: not yet).
static float phoneSince(PhoneRun o, float y) { for (int k = 0; k < 4; k++) if (y < o.at[k + 1]) return o.tau - o.when[k] - o.takes[k] * pow(1.0 - sqrt(max(0.0, 1.0 - (y - o.at[k]) / (o.at[k + 1] - o.at[k]))), 0.75); return -1.0; }
static void phoneBead(thread PhoneWater &o, float2 n, float r, float w) { float l = length(n); if (l > 1.0 + w / r) return; float c = smoothstep(1.0 + 0.7 * w / r, 1.0 - max(0.10, 0.9 * w / r), l) * min(1.0, 1.5 * r / w); if (c > o.there) { o.there = c; o.n = n / max(1.0, l); o.r = r; } }
/// `p`: metres on the pane, across from its left and down from its top. `w`: metres to a dot. `slots`: how many of its drops may run at a time.
static PhoneWater phoneWater(float2 p, float2 size, float pane, float t, float w, int slots) {
    PhoneWater o; o.n = 0.0; o.there = 0.0; o.r = 1.0; o.film = 0.0; PhoneRun run[2]; for (int k = 0; k < slots; k++) run[k] = phoneRun(pane, float(k), size, t);
    for (int k = 0; k < 3; k++) {
        float cell = k == 0 ? 0.036 : k == 1 ? 0.0165 : 0.021; float2 i = floor(p / cell + (k == 2 ? 0.0 : pane * 0.37)), h = hash2(i + pane * 5.0 + float(k) * 40.0), at = (i + 0.5 + (h - 0.5) * 0.42 - (k == 2 ? 0.0 : pane * 0.37)) * cell; float big = hash1(i + pane * 3.0 + float(k) * 9.0 + 5.1), r;
        if (k < 2) { float low = at.y / size.y; if (big > (k == 0 ? 0.13 + 0.26 * low : 0.22 + 0.22 * low) + 0.30 * (noise1(at * 11.0 + pane * 5.0) - 0.5)) continue; float q = hash1(i + 90.0 + pane); r = cell * (0.075 + (k == 0 ? 0.15 : 0.12) * q * q); }
        else { if (p.y < size.y - 0.034 || big > 0.62) continue; r = 0.0022 + 0.0042 * h.y * h.y; at.y = size.y - 0.0125 - 0.55 * r; }      // (What has gathered on the bar.)
        for (int j = 0; j < slots; j++) { if (abs(at.x - run[j].x) > 0.025 || at.y < run[j].at[0] - 0.012) continue; if (abs(at.x - phonePath(run[j], at.y)) < run[j].large + r && phoneSince(run[j], at.y) > 0.0) r *= smoothstep(run[j].whole - 3.5, run[j].whole - 0.2, run[j].tau); }      // (taken in; another grows there)
        if (r > 2e-4) { float2 d = (p - at) / r; d.x += 0.8 * d.y * (h.x - 0.5); d += (k == 2 ? 0.10 : 0.26) * sin(d.yx * float2(1.5, 1.9) + 6.283 * h) - 0.10; phoneBead(o, d * float2(0.86 + 0.34 * h.y, d.y < 0.0 ? 0.80 : 1.0), r, w); }   // (None is round: they lean, and have run into one another.)
    }
    for (int j = 0; j < slots; j++) {
        PhoneRun e = run[j]; if (abs(p.x - e.x) > 0.022 || p.y < e.at[0] - 0.05) continue;
        // Itself: it grows, sags, and is drawn out by its speed.
        float y = e.at[0], fast = 0.0; for (int k = 0; k < 4; k++) if (e.tau > e.when[k]) { float q = min(1.0, (e.tau - e.when[k]) / e.takes[k]), s = pow(q, 1.3333); y = e.at[k] + (e.at[k + 1] - e.at[k]) * s * (2.0 - s); fast = q < 1.0 ? (e.at[k + 1] - e.at[k]) / e.takes[k] * 2.0 * (1.0 - s) * min(1.0, q * 6.0) : 0.0; }
        float r = e.large * smoothstep(0.0, 0.85, e.tau / e.when[0]) * (1.0 - 0.14 * min(1.0, fast * 3.0)); float2 d = float2(p.x - phonePath(e, p.y), p.y - y);
        if (r > 3e-4 && abs(d.y) < 0.05) { float tail = r * (1.25 + 0.30 * smoothstep(0.6, 1.0, e.tau / e.when[0]) + 9.0 * min(0.35, fast)), up = saturate(-d.y / tail); phoneBead(o, float2(d.x / max(0.12, 1.0 - 0.55 * up * min(1.0, fast * 5.0)), d.y < 0.0 ? d.y * r / tail : d.y) / r, r, w); }
        // What it leaves: wet glass, narrower and gone in a second or two, and small beads where the film tore.
        if (p.y > e.at[0] && p.y < y) {
            float since = phoneSince(e, p.y), half_ = e.large * (0.62 + 0.5 * (noise1(float2(p.y * 130.0, e.seed)) - 0.5)) * exp(-since * 0.55); o.film = max(o.film, smoothstep(half_ + 0.7 * w, half_ - 0.7 * w, abs(d.x)) * exp(-since * 1.5) * smoothstep(0.0, 0.03, y - p.y));
            float i = floor(p.y / 0.0125); float2 h = hash2(float2(i, e.seed)); if (h.x < 0.62) { float2 at = float2(0.0, (i + 0.5 + 0.55 * (h.y - 0.5)) * 0.0125); at.x = phonePath(e, at.y) + 0.0012 * (h.x - 0.3); float s = (0.0010 + 0.0027 * pow(fract(h.y * 7.0), 2.5)) * smoothstep(0.10, 0.45, since) * smoothstep(e.whole - 0.2, e.whole - 4.0 * (0.4 + h.y), e.tau); if (s > 2e-4) phoneBead(o, (p - at) * float2(1.0, 0.8) / s, s, w); }
        }
    }
    return o;
}
/// Whether the frame of the front, or the pillar at its left, stands between the eye and the inside along `d`. (The receiver swung
/// across the pillar: "the telephone box swinging telephone often clips through the front left pillar".)
static float phoneFrame(float3 d) {
    float3 front = phoneEye + d * ((-0.47 - phoneEye.y) / d.y), glass = phoneEye + d * ((-0.443 - phoneEye.y) / d.y); float left = phoneEye.y + d.y * ((-0.47 - phoneEye.x) / d.x);
    float f = max(smoothstep(-0.473, -0.470, front.x) * step(front.x, 0.47), smoothstep(-0.473, -0.470, glass.x) * step(glass.x, 0.47)); return max(f, step(0.0, d.x) * smoothstep(-0.473, -0.470, left) * smoothstep(-0.412, -0.415, left));
}
/// The wind in the verge, by the clock and not by the song: how far what is seen at `uv` has been carried. `BoxFog` holds in its third
/// place how far each dot of the grass can go (how high on its blade, over how far off; 0 where no grass is), so the feet stand still.
static float2 phoneWind(float2 uv, float t, texture2d<float> fog) {
    constexpr sampler soft(filter::linear, address::clamp_to_edge); if (uv.y < 0.33) return 0.0; float m = fog.sample(soft, uv, level(0.0)).b; if (m < 0.05) return 0.0;
    float far = -log2(max(0.03, uv.y - 0.40)), x = (uv.x - 0.5) * (1.0 + far), gust = noise1(float2(x * 1.3 - t * 0.62, far * 0.9 + t * 0.05)), own = noise1(float2(x * 3.6 - t * 0.85, far * 1.4 + 7.0)) - 0.5, go = 0.30 * (gust - 0.36) + 0.12 * own + 0.010 * sin(t * 3.7 + x * 9.0 + far * 2.0);   // (By doublings of the distance: finer steps would crimp the blades.)
    float at = fog.sample(soft, uv - float2(go * m * m * 0.13, 0.0), level(0.0)).b; if (at < 0.05) return 0.0; at = min(at, m + 0.12); float2 by = float2(go, -abs(go) * 0.45) * at * at * 0.13; return kept(uv, by);
}
fragment half4 wlPhoneBackground(PhoneIn in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], array<texture2d<float>, 5> pic [[texture(0)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge), tile(filter::linear, mip_filter::linear, address::repeat);
    float wide = u.size.x / u.size.y, own = 16.0 / 9.0; float2 p = at2(in.position, u), uv = float2(p.x, -p.y) / float2(own, 1.0); float zoom = min(1.0, own / wide); uv = uv * zoom + float2(wide < own ? mix(0.5, 0.555, smoothstep(1.6, 0.8, wide)) : 0.5, wide > own ? mix(0.31, 0.5, zoom) : 0.5);
    float3 ahead = normalize(phoneTo - phoneEye), side = normalize(cross(ahead, float3(0, 0, 1))), high = cross(side, ahead); float2 q = (uv - 0.5) * 2.0 * phoneLens; float3 d = ahead + side * q.x - high * q.y * (9.0 / 16.0); float dot_ = 2.0 * phoneLens / (tall(u) * own) / zoom; gradient2d there = gradient2d(dfdx(uv), dfdy(uv));
    // Which pane, if any: those in front, or those of the open door at the left.
    float across = -1.0, down = 0.0, far = 1e3; int set = 0; { float t = (-0.443 - phoneEye.y) / d.y; float3 h = phoneEye + d * t; float x = h.x + 0.38; if (x > 0.0 && x < 0.76 && h.z > phoneRows.x && h.z < phoneRows.y) { across = x / 0.76; down = phoneRows.y - h.z; far = t; set = 1; } }
    if (set == 0) { float3 n = float3(-phoneWay.y, phoneWay.x, 0.0); float t = dot(phoneHinge - phoneEye, n) / dot(d, n); float3 h = phoneEye + d * t; float x = dot(h - phoneHinge, phoneWay); if (t > 0.0 && x > 0.05 && x < phoneWide - 0.045 && h.z > phoneRows.x && h.z < phoneRows.y) { across = 1.0 - x / phoneWide; down = phoneRows.y - h.z; far = t; set = 2; } }
    float pane = 0.0; if (set > 0) { float row = down / phoneRows.z, bar = abs(row - round(row)) * phoneRows.z, mid = abs(across - 0.5) * (set == 1 ? 0.76 : phoneWide); pane = smoothstep(0.011, 0.013, bar) * smoothstep(0.010, 0.012, mid); if (row < 0.3 || row > 3.7) pane = smoothstep(0.010, 0.012, mid); }
    float2 seen_ = uv; uv -= phoneWind(uv, u.time, pic[1]);   // (the grass)
    float3 lamps = pic[0].sample(fine, uv).rgb, tone = pic[2].sample(fine, uv).rgb; tone *= tone * 3.0; PhoneWater w; w.n = 0.0; w.there = 0.0; w.r = 1.0; w.film = 0.0; float dots = 0.0;     // (how many dots its half is wide)
    if (pane > 0.0) {
        // The verge through both sides of the box: green as it is outside, and soft, for there is wet glass before it twice.
        constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge); float verge = pane * smoothstep(0.15, 0.40, pic[1].sample(soft, uv, level(0.0)).b);
        lamps = mix(lamps, pic[0].sample(soft, uv, level(3.2)).rgb, verge * 0.94); tone = mix(tone, float3(1.02, 1.39, 0.60), verge * 0.26);
        float2 size = float2(0.5 * (set == 1 ? 0.76 : phoneWide), phoneRows.z); float2 k = float2(across < 0.5 ? 0.0 : 1.0, floor(down / size.y)); float dot2 = dot_ * far; w = phoneWater(float2((2.0 * across - k.x) * size.x, down - k.y * size.y), size, float(set) * 8.0 + k.y * 2.0 + k.x, u.time, dot2, set == 1 ? 2 : 1); w.there *= pane; w.film *= pane;
        // A drop shows what is behind it upside down, and small: so small that it is read from the soft copies of the picture.
        if (w.there > 0.0) { dots = w.r / dot2; float3 b = pic[0].sample(soft, uv - w.n * float2(0.026, 0.060), level(log2(max(1.0, 66.0 / max(dots, 0.7))))).rgb; lamps = mix(lamps, b, w.there); }
    }
    lamps *= lamps; float3 sum = tone * (lamps.x * in.lamp + lamps.y * in.bad * 1.3);
    // The receiver, swinging on its cord behind the glass: as slowly as a cord of that length does, and never as far as the pillar.
    { float2 at = phoneSeen(phonePivot, ahead, side, high), o = (uv - at) * float2(own, 1.0); float l = length(o) / 0.20, a = 0.085 * sin(u.time * 4.0) * (0.75 + 0.25 * sin(u.time * 0.31)) * (1.0 + 0.10 * l) + 0.018 * in.gust * sin(u.time * 4.0 + 1.0); o = turn2(o, a); float2 from = (at + o / float2(own, 1.0) - phoneReceiver.xy) / phoneReceiver.zw;
      if (all(from == saturate(from))) { float2 r = pic[3].sample(fine, from, there).rg; float a_ = smoothstep(0.05, 0.95, r.y) * (set == 2 ? 0.0 : set == 1 ? pane : 1.0 - phoneFrame(d)); sum = mix(sum, r.x * r.x * (in.lamp + in.bad * 0.9), a_ * (1.0 - 0.8 * w.there)); } }
    if (pane > 0.0) {
        float3 ink = album(stops, 0.4 + 4.0 * (set == 1 ? 10.0 + across * 14.0 : across * 10.0) / 24.0, 0.76); ink /= max(0.35, max(ink.x, max(ink.y, ink.z))); 
        // Breath and dirt on the glass hold the light, but not where water is, or was a moment ago.
        sum += pane * (ink * 0.7 + 0.3 * in.lamp) * (0.030 + 0.45 * lamps.x) * 0.16 * (1.0 - max(w.there, 0.80 * w.film));
        // Water has no colour. Its upper rim is dark; low in it stands the lamp, a point, on the side away from it; and what is left of that is the night.
        if (w.there > 0.0) { float3 lamp = (in.lamp + in.bad * 0.6) * mix(1.0, 0.45, down / 1.7); float2 at = w.n - float2(clamp((set == 1 ? across - 0.55 : -0.8) * 0.8, -0.45, 0.45), 0.46); float much = min(1.0, dots / 2.6); sum *= 1.0 - w.there * much * (0.62 * smoothstep(0.05, 0.95, -w.n.y) + 0.20 * smoothstep(0.55, 1.0, length(w.n))); sum += w.there * much * lamp * (0.40 * mix(0.35, 1.0, much) * exp(-dot(at, at) * 13.0) + 0.035 * smoothstep(0.1, 0.9, w.n.y)); }
    }
    // What drips from the roof and the door: clear, thin and quick.
    { float3 l[3] = { in.falls0, in.falls1, in.falls2 }; float thin = max(0.9 * zoom / tall(u), 0.0008); for (int k = 0; k < 3; k++) { float2 o = float2((seen_.x - l[k].x) * own, l[k].y - seen_.y); if (abs(o.x) > 0.004 || o.y < -0.004 || o.y > l[k].z + 0.004) continue; float c = exp(-o.x * o.x / (thin * thin)) * smoothstep(-0.002, 0.001, o.y) * smoothstep(l[k].z + 0.002, 0.3 * l[k].z, o.y); sum = mix(sum, sum * 0.62 + (in.lamp + in.bad * 0.5) * 0.045, 0.75 * c); } }
    // The fog. Its light comes as far as the bass carries it; banks of it drift, and a snare drives them on.
    float2 fog = 0.25 * (pic[1].sample(fine, uv + float2(0.0011, 0.0006)).rg + pic[1].sample(fine, uv - float2(0.0011, 0.0006)).rg + pic[1].sample(fine, uv + float2(-0.0004, 0.0019)).rg + pic[1].sample(fine, uv - float2(-0.0004, 0.0019)).rg); fog *= fog; float bank = pic[4].sample(tile, float2(uv.x * 0.80 - u.time * 0.026, uv.y * 0.75 + u.time * 0.004)).r, wisp = pic[4].sample(tile, float2(uv.x * 2.1 - u.time * 0.052 - 0.30 * in.lean, uv.y * 1.7 - u.time * 0.010 + 0.08 * in.lean) + (bank - 0.5) * 0.25).g, thick = max(0.22, 1.0 + 1.35 * (bank - 0.5) + 1.05 * (wisp - 0.5));
    float f = pow(max(fog.x, 1e-4), in.reach) * mix(1.0, thick, smoothstep(0.9, 0.30, fog.x)) * (1.0 - 0.72 * pane); sum += mix(in.far, in.air, smoothstep(0.03, 0.34, fog.x)) * f * 0.62; sum += in.night * (lamps.z * tone * 0.018 + fog.y * 0.011 * thick);
    // Rain, seen where the light is.
    float glow = pic[1].sample(fine, uv, level(3.5)).r; glow *= glow; float rain = 0.0; for (int k = 0; k < 5; k++) {
        float z = 1.0 + 0.62 * float(k), slant = in.lean * (1.0 - 0.07 * float(k)) + 0.02 * float(k % 2), many = 26.0 * z, tall_ = 5.2 * sqrt(z); float2 r = float2((p.x + p.y * slant) * many + float(k) * 17.3, p.y * tall_); float i = floor(r.x), h = hash1(float2(i, float(k) + 2.0)), own_ = 0.35 + 0.65 * hash1(float2(i, float(k) + 31.0)), y = r.y + u.time * tall_ * (2.3 - 0.22 * float(k)) * (0.88 + 0.24 * h) + h * 31.0, j = floor(y), g = hash1(float2(i * 1.7, j + float(k) * 9.0)); if (g < 0.70) continue;
        float x = abs(fract(r.x) - 0.5 - 0.7 * (hash1(float2(i, j)) - 0.5)) / many, yy = fract(y), long_ = 0.30 + 0.55 * hash1(float2(j, i)), thin = (0.00035 + 0.00085 * g * g) / sqrt(z) + 0.35 / tall(u); rain += exp(-x * x / (thin * thin)) * smoothstep(0.0, 0.6 * long_, yy) * smoothstep(long_ + 0.08, long_, yy) * (0.15 + 0.85 * g * g) * own_ / sqrt(z);
    }
    sum += rain * (in.air * pow(glow, 1.35) * 0.27 + in.night * 0.0012) * in.wets * (1.0 + 1.4 * in.gust);
    return finish(sum * 1.35, in.position, u);
}

// MARK: - Music Box

// ------------------------------------------------------------- music box
// The works of a music box from very close. The comb (`MusicComb`, and in `MusicMore` how much of a dot it covers) and all that
// lies behind it (`MusicWorks`) were shot in Blender apart from each other, by four lamps each. Every tooth is a note, long low ones at
// the left: here it is bent up as far as its note stands out, trembles and shines. The pins are the song itself: the cylinder turns
// up behind the comb, so what one sees on it are the notes that have just been struck, going away over the top.
constant float3 musicEye = float3(-1.9, -9.6, 7.6), musicTo = float3(-0.3, -0.16, 0.84); constant float musicLens = 0.33333;
constant int musicTeeth = 50, musicSlots = 60; constant float musicPitch = 0.12, musicLeft = -2.94, musicTip = 0.055, musicTop = 1.0; constant float2 musicAxis = float2(1.105, 1.02); constant float musicRound = 0.93;
constant float musicTurns = 0.44, musicStep = 0.0480;      // how fast it turns (radians a second); from one place for a pin to the next
static float musicRoot(float n) { return musicTip - (1.95 - 1.42 * pow(clamp(n / 49.0, 0.0, 1.0), 0.72)); }
static float musicAt(float n) { return 0.035 + 0.83 * n / 49.0; }
struct MusicEye { float3 ahead, side, high; float2 mid; float zoom; };
static MusicEye musicEyes(U u) { MusicEye e; e.ahead = normalize(musicTo - musicEye); e.side = normalize(cross(e.ahead, float3(0, 0, 1))); e.high = cross(e.side, e.ahead); float wide = u.size.x / u.size.y, own = 16.0 / 9.0; e.zoom = min(1.0, own / wide); e.mid = float2(wide < own ? mix(0.5, 0.40, smoothstep(1.6, 0.8, wide)) : 0.5, wide > own ? mix(0.42, 0.5, e.zoom) : 0.5); return e; }
/// Where a point is in the 16:9 picture (0...1, down), and how far off.
static float3 musicSeen(float3 p, MusicEye e) { float3 w = p - musicEye; float z = dot(w, e.ahead); return float3(0.5 + dot(w, e.side) / (z * 2.0 * musicLens), 0.5 - dot(w, e.high) / (z * 2.0 * musicLens) * (16.0 / 9.0), z); }
static float2 musicUV(float4 position, U u, MusicEye e) { float2 p = at2(position, u); return float2(p.x * (9.0 / 16.0), -p.y) * e.zoom + e.mid; }
static float3 musicRay(float2 uv, MusicEye e) { float2 q = (uv - 0.5) * 2.0 * musicLens; return e.ahead + e.side * q.x - e.high * q.y * (9.0 / 16.0); }
static float musicHit(S s, int from, float half_, float end) { float f = 0.0; for (int k = from; k < from + 4; k++) { float4 e = s.hits[k]; if (e.x > end) continue; f = max(f, e.y / max(0.3, smoothstep(0.0, 0.07, e.x)) * exp2(-e.x / half_) * (1.0 - smoothstep(end * 0.65, end, e.x))); } return f * (1.0 - s.state.y); }
/// Is there a pin for note `n` at the `m`-th place round the cylinder (0...1: how tall it stands)? With a song: was the note struck
/// when that place passed the comb. Without one: a slow tune of its own.
static float musicTune(float n, float m) {
    float bar = floor(m / 28.0), step_ = m - bar * 28.0, a = hash1(float2(bar, 2.0)), root = 4.0 + floor(a * 9.0); const float when[7] = { 0.0, 4.0, 8.0, 13.0, 16.0, 20.0, 25.0 }; const float up[7] = { 0.0, 12.0, 19.0, 24.0, 28.0, 31.0, 36.0 }; float there = 0.0;
    for (int k = 0; k < 7; k++) { int j = int(floor(hash1(float2(bar, float(k) + 5.0)) * 6.99)); if (abs(step_ - when[k]) < 0.5 && (abs(root + up[k == 0 ? 0 : j] - n) < 0.5 || (k % 3 == 0 && abs(root + up[(j + 2) % 7] - n) < 0.5))) there = 1.0; }
    return there;
}
static float musicPin(S s, float n, float m, float t) {
    if (s.state.y < 0.5 && floor(hash1(float2(n, floor(m / 3.0) + 3.0)) * 2.999) != m - floor(m / 3.0) * 3.0) return 0.0;
    float ago = t - m * musicStep / musicTurns; if (ago < 0.0) return 0.0; float x = musicAt(n), now = 0.0;
    if (s.state.y < 0.99 && ago < 5.7) {
        float step_ = musicStep / musicTurns, a = heard(s, ago, x), before = heard(s, ago + 2.0 * step_, x), after = heard(s, max(0.0, ago - 1.2 * step_), x), round_ = 0.25 * (heard(s, ago, x - 0.030) + heard(s, ago, x + 0.030) + heard(s, ago, x - 0.055) + heard(s, ago, x + 0.055));
        now = smoothstep(0.030, 0.070, max(a, after) - before) * smoothstep(0.010, 0.035, max(a, after) - round_) * smoothstep(0.20, 0.34, after);
    }
    return mix(now, musicTune(n, m), s.state.y);
}
/// How far tooth `n` is bent (0...1).
static float musicBent(S s, float n, float t) {
    float x = musicAt(n), b = bandAt(s, x), out_ = smoothstep(-0.03, 0.05, b - 0.25 * (bandAt(s, x - 0.030) + bandAt(s, x + 0.030) + bandAt(s, x - 0.055) + bandAt(s, x + 0.055))), v = min(1.0, 1.25 * stands(s, x) * (0.22 + 0.78 * out_) + 0.10 * crisp(b)), own = 0.0; if (s.state.y > 0.01) { float now = t * musicTurns / musicStep, m = floor(now); for (int k = 0; k < 28; k++) own = max(own, musicTune(n, m - float(k)) * exp(-(now - m + float(k)) * musicStep / musicTurns * 1.7)); }
    return mix(v, own, s.state.y);
}
struct MusicLamps { float3 back, warm, fill, drum; };
static MusicLamps musicLamps(U u, Stops stops, S s) {
    MusicLamps o; float still = s.state.y, t = u.time; float3 a = album(stops, 0.0, 0.76), b = album(stops, 1.7, 0.72), c = album(stops, 3.2, 0.66); a /= max(0.35, max(a.x, max(a.y, a.z))); b /= max(0.35, max(b.x, max(b.y, b.z))); c /= max(0.35, max(c.x, max(c.y, c.z))); float3 gold = float3(1.0, 0.74, 0.44);
    float sings = 0.0; for (int k = 0; k < 4; k++) sings += softStand(s, 0.33 + 0.10 * float(k)) / 4.0; float low = min(1.1, 0.30 * lowNow(s) + 0.95 * softStand(s, 0.12));
    o.warm = mix(a, gold, 0.82) * mix(0.150 + 0.38 * (0.30 * sungNow(s) + sings), 0.165 + 0.095 * sin(t * 0.60), still); o.back = mix(b, gold, 0.10) * mix(0.20 + 0.70 * musicHit(s, 0, 0.13, 0.45), 0.22 + 0.15 * sin(t * 0.47 + 2.0), still); o.drum = mix(c, gold, 0.62) * mix(0.115 + 0.85 * low, 0.28 + 0.16 * sin(t * 0.52 + 4.0), still); o.fill = mix(b, gold, 0.25) * mix(0.045 + 0.12 * musicHit(s, 8, 0.11, 0.38), 0.03, still); return o;
}
struct MusicIn { float4 position [[position]]; float3 back [[flat]], warm [[flat]], fill [[flat]], drum [[flat]]; uint4 b0 [[flat]], b1 [[flat]], b2 [[flat]], b3 [[flat]]; };
vertex MusicIn wlMusicVertex(uint v [[vertex_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    MusicIn o; o.position = float4(float2(float((v << 1) & 2), float(v & 2)) * 2.0 - 1.0, 0.0, 1.0); MusicLamps l = musicLamps(u, stops, s); o.back = l.back; o.warm = l.warm; o.fill = l.fill; o.drum = l.drum;
    uint b[16]; for (int k = 0; k < 16; k++) b[k] = 0; for (int n = 0; n < musicTeeth; n++) b[n / 4] |= uint(255.0 * saturate(musicBent(s, float(n), u.time)) + 0.5) << (8 * (n % 4));
    o.b0 = uint4(b[0], b[1], b[2], b[3]); o.b1 = uint4(b[4], b[5], b[6], b[7]); o.b2 = uint4(b[8], b[9], b[10], b[11]); o.b3 = uint4(b[12], 0, 0, 0); return o;
}
static float musicByte(MusicIn in, int n) { if (n < 0 || n >= musicTeeth) return 0.0; const uint4 b[4] = { in.b0, in.b1, in.b2, in.b3 }; return float((b[n / 16][(n / 4) % 4] >> uint(8 * (n % 4))) & 255u) / 255.0; }
fragment half4 wlMusicGround(MusicIn in [[stage_in]], U u [[buffer(0)]], array<texture2d<float>, 5> pic [[texture(0)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge); MusicEye e = musicEyes(u); float2 uv = musicUV(in.position, u, e); float3 c = pic[1].sample(fine, uv).rgb, tone = pic[4].sample(fine, uv).rgb; float more = pic[2].sample(fine, uv).b; c *= c; more *= more; tone *= tone * 3.0; c = c * c / (c + 0.07);
    // Stains and rubbed places turn with the cylinder.
    float3 d = musicRay(uv, e); float2 o = musicEye.yz - musicAxis, w = d.yz; float A = dot(w, w), B = dot(o, w), C = dot(o, o) - musicRound * musicRound, D = B * B - A * C; float worn = 1.0; if (D > 0.0) { float t = (-B - sqrt(D)) / A; float3 h = musicEye + d * t; if (h.x > -3.15 && h.x < 3.15) { float a = atan2(h.z - musicAxis.y, h.y - musicAxis.x) + u.time * musicTurns, edge = smoothstep(0.0, 0.03, D); float2 q = float2(h.x * 1.3, a * 1.6); worn = mix(1.0, 0.62 + 0.76 * layers<3>(q * 2.1 + 9.0) + 0.16 * (noise1(float2(h.x * 90.0, a * 2.0)) - 0.5), edge); } }
    return finish((c.x * in.back * 1.10 + c.y * in.warm + c.z * in.fill + more * in.drum) * tone * worn * mix(0.50, 1.0, smoothstep(-0.02, 0.24, uv.x)) * 1.15, in.position, u);
}
struct MusicPin { float4 position [[position]]; float2 at; float2 half_ [[flat]]; float soft [[flat]]; float3 light [[flat]], tip [[flat]], edge [[flat]]; float shade [[flat]]; float glint [[flat]]; };
vertex MusicPin wlMusicPin(uint v [[vertex_id]], uint i [[instance_id]], U u [[buffer(0)]], Stops stops [[buffer(1)]], S s [[buffer(3)]]) {
    MusicPin o; o.position = float4(0, 0, -2, 1); o.at = 0.0; o.half_ = 1.0; o.soft = 1.0; o.light = o.tip = o.edge = 0.0; o.glint = 0.0; int count = musicTeeth * musicSlots; int lot = int(i) / count; bool shadow = lot < 2, other = lot % 2 == 1; int k = int(i) % count, n = k % musicTeeth, j = k / musicTeeth; o.shade = shadow ? 1.0 : 0.0;
    float now = u.time * musicTurns / musicStep, m = floor(now) - float(j) + 1.0, up = other ? step(0.945, hash1(float2(float(n) * 3.1, m + 0.5))) * step(0.25, noise1(float2(float(n) * 0.13, m * 0.09))) : musicPin(s, float(n), m, u.time); if (up < 0.05) return o;
    // (All shadows come first: one that lay over a pin made it look like glass.) Its angle: at the comb (0) when its note was struck, and since then up and over.
    float h1 = hash1(float2(float(n), m)), a = 0.06 + (now - m + (other ? 0.9 * (h1 - 0.5) : 0.35 * (h1 - 0.5))) * musicStep; float3 out_ = float3(0.0, -cos(a), sin(a)); if (a > 2.55) return o; float3 base = float3(musicLeft + musicPitch * (float(n) + (other ? 0.5 : 0.0)) + 0.012 * (h1 - 0.5), musicAxis.x, musicAxis.y) + out_ * musicRound, lean = normalize(out_ + float3(0.10 * (hash1(float2(m, float(n))) - 0.5), 0.0, 0.06 * (h1 - 0.5))), tip = base + lean * 0.098 * up; float r = 0.0155;
    MusicEye e = musicEyes(u); float3 view = normalize(musicEye - base); if (dot(out_, view) < -0.10) return o; MusicLamps l = musicLamps(u, stops, s); float3 lamp[3] = { float3(-0.6, 3.3, 4.4), float3(-7.5, -1.6, 4.6), float3(5.5, -4.5, 7.5) }, ink[3] = { l.back * 1.5, l.warm, l.fill };
    float3 A = base, Z = tip; if (shadow) { float3 L = normalize(lamp[1] - base); float up_ = dot(L, out_); if (up_ < 0.08) return o; Z = base - (L - out_ * up_) / max(up_, 0.32) * 0.098 * up; Z = float3(Z.x, musicAxis.x, musicAxis.y) + normalize(float3(0.0, Z.y - musicAxis.x, Z.z - musicAxis.y)) * musicRound; }
    float3 a0 = musicSeen(A, e), z0 = musicSeen(Z, e); float tall_ = tall(u), px = tall_ * (16.0 / 9.0) / e.zoom; float2 pa = (a0.xy - e.mid) / e.zoom * float2(16.0 / 9.0, 1.0) * tall_, pz = (z0.xy - e.mid) / e.zoom * float2(16.0 / 9.0, 1.0) * tall_, along = pz - pa; float long_ = max(length(along), 0.5); along /= long_; float per = px / (a0.z * 2.0 * musicLens), focus = length(float3(-0.3, 0.0, 1.0) - musicEye);
    float blur = 0.30 * abs(a0.z - focus) / focus * per, rad = r * per * (shadow ? 1.15 : 1.0), pad = rad + blur * 1.6 + 1.5; float2 c = float2(v == 1 || v == 2 || v == 4 ? 1.0 : 0.0, v == 2 || v == 4 || v == 5 ? 1.0 : -1.0); float t = mix(-pad, long_ + pad, c.x), x = c.y * pad; float2 p = pa + along * t + float2(-along.y, along.x) * x;
    o.position = float4(p.x / (tall_ * u.size.x / u.size.y) * 2.0, -p.y / tall_ * 2.0, 0.0, 1.0); o.at = float2(x, t); o.half_ = float2(rad, long_); o.soft = max(0.8, blur); 
    // Steel in the light of the three lamps: a line of it along the pin, on the side that turns to each, and its flat end.
    float3 S_ = normalize(cross(lean, view)), F = cross(S_, lean); float3 sum = 0.0, end = 0.0; float where_ = 0.0, much = 0.0; for (int q = 0; q < 3; q++) { float3 L = normalize(lamp[q] - base), H = normalize(L + view); float2 hh = float2(dot(H, S_), dot(H, F)); float g = pow(saturate(length(hh)), 24.0) * smoothstep(-0.25, 0.25, dot(L, out_)); float3 add = ink[q] * (0.10 + 1.5 * g); sum += add; end += ink[q] * (0.12 + 2.6 * pow(saturate(dot(H, lean)), 18.0)); float w = dot(add, float3(0.33)); where_ += w * clamp(hh.x / max(0.2, length(hh)), -0.9, 0.9); much += w; }
    o.light = sum * float3(1.0, 0.86, 0.66); o.tip = end * float3(1.0, 0.90, 0.74); o.edge = float3(where_ / max(1e-4, much), 0.0, 0.0); o.glint = glint(s, h1, 0.30) * (1.0 - s.state.y) + (other ? 0.0 : 0.9 * smoothstep(0.40, 0.0, abs(a - 0.30))); return o;
}
fragment half4 wlMusicPinFragment(MusicPin in [[stage_in]], U u [[buffer(0)]]) {
    float t = clamp(in.at.y, 0.0, in.half_.y), l = length(float2(in.at.x, in.at.y - t)), there = 1.0 - smoothstep(in.half_.x - in.soft, in.half_.x + in.soft, l); there *= min(1.0, in.half_.x / in.soft * 1.15); if (there < 0.004) discard_fragment();
    if (in.shade > 0.5) return half4(0.0h, 0.0h, 0.0h, half(there * 0.55 * (1.0 - 0.6 * t / in.half_.y)));
    float x = in.at.x / in.half_.x, line = exp(-pow((x - in.edge.x) / 0.42, 2.0)), foot = smoothstep(0.0, 0.35, t / in.half_.y), end = smoothstep(in.half_.x * 1.6, 0.0, in.half_.y - in.at.y);
    float3 c = in.light * (0.10 + 1.25 * line) * mix(0.35, 1.0, foot) + in.tip * end * 0.45; c *= 1.0 + 2.6 * in.glint; half4 f = finish(c * 1.25, in.position, u); return half4(f.rgb * half(there), half(there));
}
fragment half4 wlMusicComb(MusicIn in [[stage_in]], U u [[buffer(0)]], array<texture2d<float>, 5> pic [[texture(0)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge), swung(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(8)); MusicEye e = musicEyes(u); float2 uv = musicUV(in.position, u, e); gradient2d there = gradient2d(dfdx(uv), dfdy(uv)); float3 d = musicRay(uv, e); float3 flat_ = musicEye + d * ((musicTop - musicEye.z) / d.z);
    float3 sum = 0.0; float cover = 0.0; int first = int(round((flat_.x - musicLeft) / musicPitch));
    if (flat_.y < musicRoot(clamp(float(first), 0.0, 49.0)) + 0.02 || flat_.x < musicLeft - 0.09 || flat_.x > musicLeft + 49.0 * musicPitch + 0.09) first = -9;     // (the comb's back, which holds still)
    if (first == -9) { float3 more = pic[2].sample(fine, uv, there).rgb, c = pic[0].sample(fine, uv, there).rgb, tone = pic[3].sample(fine, uv, there).rgb; c *= c; c = c * c / (c + 0.05); tone *= tone * 3.0; cover = more.x; sum = (c.x * in.back * 0.34 + c.y * in.warm + c.z * in.fill + more.y * more.y * in.drum) * tone; }
    else { int order[3] = { first, first - 1, first + 1 }; for (int a = 0; a < 2; a++) for (int b = 0; b < 2 - a; b++) if (musicByte(in, order[b]) < musicByte(in, order[b + 1])) { int k = order[b]; order[b] = order[b + 1]; order[b + 1] = k; }
    // The one that is bent furthest lies over its neighbours; side by side they share what is between them, with no seam.
    float room = 1.0; for (int side = 0; side < 3; side++) {
        int n = order[side]; if (n < 0 || n >= musicTeeth) continue; float bent = musicByte(in, n), root = musicRoot(float(n)), long_ = musicTip - root, mid = musicLeft + musicPitch * float(n);
        // A pin lifts its tip by a millimetre or so, a long tooth more than a short one, and lets it go at once. It is one tooth all the while; that it rings is seen as softness along its swing.
        float lift = (0.150 - 0.045 * float(n) / 49.0) * bent * (0.35 + 0.65 * bent); float3 h = flat_; float f = 0.0; for (int j = 0; j < 4; j++) { f = clamp((h.y - root) / long_, 0.0, 1.15); h = musicEye + d * ((musicTop + lift * f * f * (1.5 - 0.5 * f) - musicEye.z) / d.z); }
        float own = saturate((musicPitch * 0.5 + 0.003 - abs(h.x - mid)) / 0.006); if (own <= 0.0 || h.y > musicTip + 0.05) continue; float2 at = musicSeen(float3(h.xy, musicTop), e).xy; gradient2d swing = gradient2d(there.dPdx, there.dPdy * (1.0 + 4.0 * bent * f * f)); float3 more = pic[2].sample(swung, at, swing).rgb, q = pic[0].sample(swung, at, swing).rgb, tone = pic[3].sample(fine, at, there).rgb; q *= q; q = q * q / (q + 0.05); tone *= tone * 3.0;
        float shine = 1.0 + bent * f * (1.9 + 3.2 * f), k = min(1.0, room / own) * own; sum += k * ((q.x * in.back * 0.34 + q.y * in.warm + q.z * in.fill + more.y * more.y * in.drum) * tone * shine + more.x * bent * bent * f * f * (in.warm + in.back) * 0.10); cover += k * more.x; room = max(0.0, room - own);
    } }
    if (cover < 0.004) discard_fragment(); half4 f = finish(sum / max(cover, 0.05) * 1.25, in.position, u); return half4(f.rgb * half(cover), half(cover));
}

// MARK: - Projector

// ------------------------------------------------------------- projector
// An old film projector at the back of an empty cinema. The beam it throws is made of the notes: it leaves the lens as
// bands of light one above the other, the lowest at the bottom, and goes out over the seats through smoke and dust. A
// kick is its lamp, which shines out of every gap of the lamp house; the voice is the light that the screen gives back
// to the seats and the walls; the reels turn as they do.
//<table
constant float3x3 prjPlane = float3x3(float3(-12.55530, 9.55825, 5.19470), float3(-0.15742, -6.55397, -0.18997), float3(9.25856, 4.29879, 1.0));   // from the picture to the plane of the reels: along the throw, up
constant float2 prjReel[2] = { float2(0.2850, 1.8650), float2(-0.3000, 1.8850) }; constant float prjPack[2] = { 0.1180, 0.0920 };
constant float2 prjLean[3] = { float2(0.200, -2.200), float2(2.200, -0.047), float2(0.530, 0.022) };
constant float3 prjEye = float3(-1.72000, -1.02000, 1.84000), prjRight = float3(0.75471, -0.65606, 0.00000), prjUp = float3(0.04907, 0.05644, 0.99720), prjAhead = float3(0.65422, 0.75260, -0.07479), prjLens = float3(0.00000, 0.29600, 1.46000); constant float2 prjFront = float2(0.64046, 0.63698);
constant float prjEnd = 14.7040, prjWide = 0.20063, prjTall = 0.14962, prjRise = 0.00952, prjZoom = 0.77778;
constant float4 prjCamX = float4(1.17399, -1.02054, 0.00000, 0.97832), prjCamY = float4(0.13569, 0.15609, 2.75769, -4.68154), prjCamW = float4(0.65422, 0.75260, -0.07479, 2.03052);
//table>
struct PrjView { float2 scale, mid; };
static PrjView prjView(U u) {   // (On an upright screen the wall goes on above the picture.)
    float wide = u.size.x / u.size.y, own = 16.0 / 9.0, x = wide / own; PrjView v; v.scale = wide > own ? float2(1.0, own / wide) : float2(max(x, 0.46), max(1.0, 0.46 / x));
    v.mid = float2(clamp(mix(0.745, 0.55, smoothstep(0.46, 0.90, v.scale.x)), 0.5 * v.scale.x, 1.0 - 0.5 * v.scale.x), v.scale.y > 1.0 ? 1.0 - 0.5 * v.scale.y : clamp(mix(0.455, 0.50, smoothstep(0.50, 0.75, v.scale.y)), 0.5 * v.scale.y, 1.0 - 0.5 * v.scale.y)); return v;
}
static float prjMean(S s, int from, int to) { float v = 0.0; for (int k = from; k < to; k++) v += s.bands[k]; return v / float(to - from); }
static float prjRing(S s, int first, float quick) { float v = 0.0; for (int k = first; k < first + 3; k++) { float4 e = s.hits[k]; if (e.x < 0.7) v = max(v, e.y * exp(-e.x * quick)); } return v * (1.0 - s.state.y); }
static float3 prjGel(float3 c, float much) { float g = dot(c, float3(0.2126, 0.7152, 0.0722)); return max(0.0, mix(float3(g), c, much)); }
/// A black and white cover gives no colours: then its lamps are two whites, a bulb's and a window's.
static float3 prjWhites(float3 c, float cool, Stops stops) {
    float much = 0.0; for (int k = 0; k < 5; k++) much += 0.2 * length(stops[k].yz); float g = dot(c, float3(0.2126, 0.7152, 0.0722)); return mix(c, g * mix(float3(1.42, 0.92, 0.50), float3(0.62, 1.00, 1.55), cool), smoothstep(0.030, 0.010, much));
}
static float3 prjLit(float3 ink, float v) { float hot = v / (v + 3.0); return ink * (v / (1.0 + v / 2.2)) + float3(0.8) * hot * hot * min(1.0, 3.0 * max(ink.r, max(ink.g, ink.b))); }
/// How bright the beam is at the height `v` in it (0 at its foot, 1 at its top): the note that belongs there, and the picture's own softness.
static float prjNote(S s, float v, float f) {
    float x = 0.04 + 0.80 * saturate(v), n = stands(s, x), still = 0.34 + 0.34 * sin(v * 7.0 + f * 0.95) * sin(v * 3.1 - f * 0.62 + 1.0); return mix(0.135 + 0.10 * bandAt(s, x) + 1.22 * n * n, still, s.state.y);
}
/// Its colour there: two of the cover's, from its foot to its top.
static float3 prjInk(Stops stops, float v) { return prjWhites(prjGel(album(stops, 0.05 + 1.95 * v, 0.68), 1.42), v, stops); }
struct PrjInk { float4 position [[position]]; float4 a0 [[flat]]; float4 a1 [[flat]]; float4 a2 [[flat]]; float4 a3 [[flat]]; float4 a4 [[flat]]; float4 a5 [[flat]]; float4 a6 [[flat]]; float4 a7 [[flat]]; float3 lamp [[flat]]; float3 screen [[flat]]; float3 walls [[flat]]; float3 beam [[flat]]; float3 fill [[flat]]; float gain [[flat]]; };
VERT(wlProjectorVertex, PrjInk) {
    float2 corner = float2(float((v << 1) & 2), float(v & 2)); PrjInk o; o.position = float4(corner * 2.0 - 1.0, 0.0, 1.0); float f = u.flow, rest = s.state.y, voice = 0.35 * prjMean(s, 20, 44) + 0.75 * sungNow(s), kick = s.flash.x < 0.7 ? s.flash.y * exp(-s.flash.x * 6.0) * (1.0 - rest) : 0.0;   // (the lamp lights a third of the picture: `flash`)
    // The lamp is never quite steady: it is an old one.
    float shiver = 1.0 + 0.045 * sin(u.time * 41.0) * sin(u.time * 7.3) + 0.03 * sin(u.time * 23.0 + 1.0); o.gain = (mix(0.62 + 0.85 * kick, 0.72, rest)) * shiver;
    float4 b[8]; float3 sum = 0.0; for (int k = 0; k < 8; k++) { float h = (float(k) + 0.5) / 8.0; float n = prjNote(s, h, f); float3 c = prjInk(stops, h); b[k] = float4(c, n); sum += c * n / 8.0; }
    o.a0 = b[0]; o.a1 = b[1]; o.a2 = b[2]; o.a3 = b[3]; o.a4 = b[4]; o.a5 = b[5]; o.a6 = b[6]; o.a7 = b[7];
    o.lamp = mix(float3(1.50, 0.56, 0.13), prjInk(stops, 0.2) * 1.5, 0.15) * (mix(0.24 + 1.55 * kick, 0.40 + 0.10 * sin(f * 0.8), rest)) * shiver;
    o.screen = mix(sum * 1.5, album(stops, 1.0, 0.80), 0.35) * mix(0.26 + 0.34 * pow(voice, 1.6), 0.36 + 0.14 * sin(f * 0.80), rest) * shiver; o.beam = sum * o.gain;
    o.walls = prjWhites(prjGel(album(stops, 3.4, 0.58), 1.3), 0.1, stops) * 0.36; o.fill = prjGel(album(stops, 3.0, 0.50), 1.1) * 0.10 + float3(0.006); return o;
}
/// A reel's four openings, in its own turning measure (metres): above 0 inside one.
static float prjOpen(float2 q) {
    float r = length(q), a = atan2(q.y, q.x), part = 1.5707963; a = abs(a - part * round(a / part)); float3 d = float3(r - 0.064, 0.1560 - r, r * sin(0.78539816 - a) - 0.0125); const float k = 0.0105; float m = min(d.x, min(d.y, d.z)); return m - k * log(exp(-(d.x - m) / k) + exp(-(d.y - m) / k) + exp(-(d.z - m) / k)) + 0.0015;
}
/// What is on the film, seen from the side and from far off: no more than large soft lights and shades that go by, and now and then another shot. `q` is across the screen and up it, 0...1.
static float prjShot(float2 q, float k, float t) {
    float2 own = hash2(float2(k, 5.0)), two = hash2(float2(k, 37.0)), at = 90.0 * hash2(float2(k, 71.0)); float side = own.x < 0.5 ? -1.0 : 1.0; float2 way = side * float2(0.16 + 0.16 * own.y, 0.06 * (two.x - 0.5)), p = turn2(q * float2(1.34, 1.0) * (2.3 + 1.1 * two.y) + t * way, 0.5 + 0.6 * own.y) + at;
    p += 1.1 * float2(noise1(p * 0.9 + float2(9.0, 0.10 * t)), noise1(p.yx * 0.9 + float2(31.0, 4.0))); p += 0.18 * noise1(turn2(p, 1.1) * 2.0); float light = smoothstep(0.26, 0.68, 0.5 * noise1(p) + 0.5 * noise1(turn2(p, 0.8) * 1.27 + 3.0));
    float2 b = turn2(q * float2(1.7, 1.0) * 1.15 + t * way * 1.8, 0.45 - 0.9 * two.x) + at.yx + 40.0; b += 0.8 * noise1(b * 1.1 + 5.0) + 0.16 * noise1(turn2(b, 1.0) * 2.2); return 0.04 + 0.96 * light * (1.0 - 0.78 * smoothstep(0.40, 0.74, 0.5 * noise1(b) + 0.5 * noise1(turn2(b, 0.8) * 1.21 + 8.0)));
}
static float prjFilm(float2 q, float t) { t /= 7.0; float k = floor(t), g = fract(t) * 7.0; q += 0.0015 * float2(sin(t * 60.0), sin(t * 91.0)); float now = prjShot(q, k, g); return g < 0.6 ? mix(prjShot(q, k - 1.0, g + 7.0), now, smoothstep(0.0, 0.6, g)) : now; }
fragment half4 wlProjectorBackground(PrjInk in [[stage_in]], U u [[buffer(0)]], Stops stops [[buffer(1)]], M m [[buffer(2)]], S s [[buffer(3)]], texture2d<float> whole [[texture(0)]],
                                     texture2d<float> open [[texture(1)]], texture2d<float> more [[texture(2)]]) {
    constexpr sampler fine(filter::linear, mip_filter::linear, address::clamp_to_edge); float2 q = in.position.xy / u.pixelScale / u.size; PrjView view = prjView(u); float2 uv = (q - 0.5) * view.scale + view.mid; float f = u.flow;
    float3 a = whole.sample(fine, uv).rgb, c = more.sample(fine, uv).rgb; a *= a * a; float solid = saturate(c.b * 1.02); c.rg *= c.rg * c.rg; solid = solid * solid * solid;
    float3 g = prjPlane * float3(uv, 1.0), edge = 0.0; float2 at = g.xy / g.z; float px = length(fwidth(at)) * 0.75 + 0.0006;
    for (int k = 0; k < 2; k++) {
        float2 p = at - prjReel[k]; float r = length(p); if (r > 0.176 || r < 0.048) continue; float turn = -u.time * 0.150 / prjPack[k] + 0.7 * float(k), sn = sin(turn), cs = cos(turn); float2 own = float2(p.x * cs + p.y * sn, p.y * cs - p.x * sn); float w = prjOpen(own), hole = smoothstep(-px, px, w);
        a *= 1.0 + 0.14 * (noise1(float2(atan2(own.y, own.x) * 9.0 + 40.0, r * 120.0)) - 0.5) + 0.10 * sin(atan2(p.y, p.x) - turn);
        if (w > -0.006) {
            float3 b = open.sample(fine, uv).rgb; b *= b * b; float deep = mix(0.005, 0.026, smoothstep(prjPack[k] - 0.001, prjPack[k] + 0.010, r));
            for (int l = 0; l < 3; l++) { float2 from = p + prjLean[l] * deep; float2 turned = float2(from.x * cs + from.y * sn, from.y * cs - from.x * sn); float soft = 0.0016 + 0.10 * deep; b[l] *= max(smoothstep(-soft, soft, prjOpen(turned)), smoothstep(0.177 - soft, 0.177 + soft, length(from))); }
            a = mix(a, b, hole); c.r *= mix(1.0, 0.30, hole); c.g *= mix(1.0, 0.25, hole);
            float2 slope = float2(prjOpen(own + float2(0.001, 0.0)) - w, prjOpen(own + float2(0.0, 0.001)) - w); slope = normalize(slope + 1e-7); slope = float2(slope.x * cs - slope.y * sn, slope.x * sn + slope.y * cs); float rim = smoothstep(-0.0034, -0.0010, w) * (1.0 - hole);
            edge += rim * (in.lamp * (k == 1 ? 0.55 : 0.12) * pow(saturate(-slope.y), 2.0) + in.screen * 0.30 * pow(saturate(slope.x), 2.0) + in.fill * 0.6 * saturate(slope.y)); a *= 1.0 - 0.30 * rim;
        }
    }
    float3 o = in.lamp * (1.0 - exp(-a.r * 0.6 * 4.6)) * 1.25 + prjLit(in.screen, a.g * 0.6 * 3.3) + prjLit(in.walls, a.b * 0.12 * 26.0) + prjLit(in.fill, c.r * 0.12 * 26.0) + prjLit(in.beam, c.g * 0.6 * 1.35) + edge;
    // The beam. Along the line of sight, in steps, through the wedge of light that starts in the lens.
    float2 t2 = float2(uv.x - 0.5, (0.5 - uv.y) * 9.0 / 16.0) / prjZoom; float3 d = normalize(prjAhead + prjRight * t2.x + prjUp * t2.y), e = prjEye - prjLens; float4 band[8] = { in.a0, in.a1, in.a2, in.a3, in.a4, in.a5, in.a6, in.a7 };
    float from = 0.0, to = 40.0; { float2 cut[6]; cut[0] = float2(e.x - prjWide * e.y, d.x - prjWide * d.y); cut[1] = float2(-e.x - prjWide * e.y, -d.x - prjWide * d.y); cut[2] = float2(e.z - (prjRise + prjTall) * e.y, d.z - (prjRise + prjTall) * d.y); cut[3] = float2(-e.z + (prjRise - prjTall) * e.y, -d.z + (prjRise - prjTall) * d.y); cut[4] = float2(0.085 - e.y, -d.y); cut[5] = float2(e.y - prjEnd, d.y);
        for (int k = 0; k < 6; k++) { float n0 = cut[k].x, n1 = cut[k].y; if (abs(n1) < 1e-5) { if (n0 > 0.0) to = -1.0; } else { float t = -n0 / n1; if (n1 > 0.0) to = min(to, t); else from = max(from, t); } } }
    if (to > from) {
        // The snare: a clear frame in the film, one white sheet among the bands, gone at once.
        float2 clear[2] = { float2(0.0), float2(0.0) }; for (int k = 0; k < 2; k++) { float4 h = s.hits[8 + k]; if (h.x < 0.45 && h.y > 0.0) clear[k] = float2(0.14 + 0.72 * fract(h.w * 9.7), h.y * exp(-h.x * 7.0) * smoothstep(0.45, 0.33, h.x) * (1.0 - s.state.y)); }
        const int steps = 17; float gap = (to - from) / float(steps), last = -1.0, start = from + gap * (0.28 + 0.44 * hash1(in.position.xy)); float3 lit = 0.0;
        for (int k = 0; k < steps; k++) {
            float3 p = e + d * (start + gap * float(k)); float y = p.y, x = p.x / (y * prjWide), h = (p.z / y - prjRise) / prjTall * 0.5 + 0.5; float2 way = float2(y * 0.55 - f * 0.085, p.z * 1.5 + p.x * 0.8);
            float smoke = noise1(way * 1.6 + float2(0.0, p.x * 1.7 + f * 0.05)) * 0.62 + noise1(way * 4.3 + float2(f * 0.05, -p.x * 3.1)) * 0.38; smoke = 0.10 + 2.5 * smoothstep(0.34, 0.84, smoke);
            // The film's own picture: lighter and darker streaks inside a band, that change as it runs.
            float at_ = saturate(h) * 8.0 - 0.5; int i = clamp(int(floor(at_)), 0, 6); float z = saturate(at_ - float(i)); z = z * z * (3.0 - 2.0 * z); float4 one = mix(band[i], band[i + 1], z); float grain_ = 0.60 + 0.80 * noise1(float2(h * 34.0 + 0.6 * x, u.time * 1.3 + h * 5.0));
            float soft = smoothstep(1.0, 0.86, abs(x)) * smoothstep(0.0, 0.05, h) * smoothstep(1.0, 0.95, h); float thick = max(0.027, last < 0.0 ? 0.0 : 1.1 * abs(h - last)); last = h; float2 c0 = (h - float2(clear[0].x, clear[1].x)) / thick; float3 ink = one.rgb * one.a * grain_ + mix(one.rgb * 1.6, float3(1.0, 0.97, 0.92), 0.62) * 1.9 * 0.027 / thick * (clear[0].y * exp(-c0.x * c0.x) + clear[1].y * exp(-c0.y * c0.y)); lit += ink * smoke * soft / (0.10 + y * (0.55 + 0.10 * y));
        }
        // Where it ends, a little of the screen can be seen, with the film on it: in the colours that the beam has there, and a little of all of them.
        if (to > 0.0 && abs((e + d * to).y - prjEnd) < 0.02) {
            float3 p = e + d * to; float h = (p.z / p.y - prjRise) / prjTall * 0.5 + 0.5, x = p.x / (p.y * prjWide); float at_ = saturate(h) * 8.0 - 0.5; int i = clamp(int(floor(at_)), 0, 6); float4 one = mix(band[i], band[i + 1], smoothstep(0.0, 1.0, saturate(at_ - float(i))));
            // (The last of the beam before it has the same lights and shades in it.)
            float film = prjFilm(float2(x * 0.5 + 0.5, h), u.time); lit *= mix(1.0, 0.40 + 0.95 * film, smoothstep(1.0, 0.72, abs(x)) * smoothstep(1.0, 0.86, h) * smoothstep(0.0, 0.16, h));
            o += (one.rgb * one.a * in.gain * 0.55 + in.beam * 0.45) * 0.78 * film * smoothstep(1.0, 0.96, abs(x)) * smoothstep(0.0, 0.03, h) * smoothstep(1.0, 0.97, h) * (1.0 - solid);
        }
        o += lit * gap * in.gain * 0.72 * (1.0 - solid);
    }
    return finish(o * 1.12, in.position, u);
}
// Dust in the beam: lit by the band it drifts through, and gone outside of it. The hats make it sparkle.
// (As thick near the lens as far from it, in the picture: how far along the throw a speck is goes by where that is on the screen. Few are large or bright, most hardly to be seen.)
VERT(wlProjectorDust, Dot) {
    float own = hash1(float2(float(n), 3.0)), two = hash1(float2(float(n), 11.0)), three = hash1(float2(float(n), 23.0)), four = hash1(float2(float(n), 41.0)), f = u.flow;
    float to = 2.0 * mix(0.640, -0.060, sqrt(0.004 + 0.996 * own)) - 1.0; float4 lens = float4(prjLens, 1.0), way = float4(0.0, 1.0, prjRise, 0.0); float y = clamp((to * dot(prjCamW, lens) - dot(prjCamX, lens)) / (dot(prjCamX, way) - to * dot(prjCamW, way)), 0.08, prjEnd - 0.2);
    float x = 1.9 * (fract(two + f * 0.006 * (0.5 + three)) - 0.5), h = fract(four - f * 0.010 * (0.4 + own) + 0.02 * sin(f * 0.5 + two * 40.0)), big = pow(fract(three * 7.31 + two), 5.0), bright = pow(fract(four * 5.17 + own), 3.2);
    x += 0.05 * sin(f * 0.4 + three * 50.0); float3 p = prjLens + float3(x * prjWide * y, y, (prjRise + (h * 2.0 - 1.0) * prjTall) * y); float4 at = float4(p, 1.0); float w = dot(prjCamW, at); float2 uv = 0.5 + 0.5 * float2(dot(prjCamX, at), -dot(prjCamY, at)) / w; PrjView view = prjView(u); uv = (uv - view.mid) / view.scale;
    float highs = prjMean(s, 48, 62), glitter = glint(s, own, 0.25); Dot o; o.position = float4(uv.x * 2.0, -uv.y * 2.0, 0.5, 1.0); o.size = max(3.0, tall(u) / view.scale.y * (0.0021 + 0.0064 * big) * mix(1.0, 3.0 / max(w, 2.0), 0.6)); o.ink = mix(prjInk(stops, h), float3(1.0), 0.45) * (prjNote(s, h, f) + 0.14) * (1.0 + 1.6 * highs * highs + 4.0 * glitter);
    o.strength = (0.26 + 0.70 * bright) * mix(1.0, 0.40, big) * smoothstep(1.0, 0.80, abs(x)) * smoothstep(0.0, 0.08, h) * smoothstep(1.0, 0.92, h) * (0.60 + 0.40 * sin(f * (1.4 + 2.0 * own) + two * 20.0)); return o;
}
/// A speck of it: soft, without an edge anywhere.
fragment half4 wlProjectorDustFragment(Dot in [[stage_in]], float2 at [[point_coord]], U u [[buffer(0)]]) {
    float2 q = at * 2.0 - 1.0; float d = saturate(1.0 - dot(q, q)), a = d * d * d * in.strength; if (a < 0.004) discard_fragment(); half4 c = finish(in.ink, in.position, u); return half4(c.rgb * half(a), half(a));
}
