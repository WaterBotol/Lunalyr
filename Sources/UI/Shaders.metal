#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>

using namespace metal;

// Per-pixel background effects, drawn by Lunalyr's own Metal view: each
// fragment under "direct rendering" below calls its effect directly. These
// do work the Canvas styles cannot: raymarched geometry, escape-time
// fractals and volumetric layering, evaluated for every pixel every frame.
//
// Each takes the album's two dominant colours so the piece is tinted by the
// record rather than arriving in some fixed palette.

static float2 rotate2(float2 p, float a) {
    float s = sin(a), c = cos(a);
    return float2(p.x * c - p.y * s, p.x * s + p.y * c);
}

static float hash21(float2 p) {
    p = fract(p * float2(233.34, 851.73));
    p += dot(p, p + 23.45);
    return fract(p.x * p.y);
}


// Ambient light varies only with its own continuous clock.
static float ambientLight(float time) { return 0.98 + 0.025 * sin(time * 0.21); }

/// Normalised, origin-centred coordinates with the aspect ratio preserved.
static float2 uvCentered(float2 position, float2 size) {
    return (position - 0.5 * size) / min(size.x, size.y);
}

// ---------------------------------------------------------------- plasma
// Stacked, drifting sine fields -- the smoothest of the set, so it sits
// quietly under text.
[[ stitchable ]] half4 wlPlasma(float2 position, half4 current,
                                float2 size, float time, float flow,
                                half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size) * 2.2;
    float v = 0.0;
    v += sin(uv.x * 1.7 + flow * 0.42);
    v += sin(uv.y * 1.4 - flow * 0.31);
    v += sin((uv.x + uv.y) * 1.1 + flow * 0.50);
    v += sin(length(uv * 1.6) - flow * 0.55);
    v = v * 0.25;

    float band = 0.5 + 0.5 * sin(v * 3.14159 + flow * 0.2);
    half3 colour = mix(tintA, tintB, half(band));
    float vignette = 1.0 - 0.35 * length(uvCentered(position, size));
    float intensity = (0.55 + 0.45 * band) * vignette * ambientLight(time);
    return half4(colour * half(intensity), 1.0h);
}

// ----------------------------------------------------------- kaleidoscope
// Polar folding over a drifting noise field, producing shifting symmetry.
[[ stitchable ]] half4 wlKaleido(float2 position, half4 current,
                                 float2 size, float time, float flow,
                                 half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float radius = length(uv);
    float angle = atan2(uv.y, uv.x);

    const float segments = 8.0;
    float wedge = 6.28318 / segments;
    angle = abs(fmod(angle + flow * 0.09, wedge) - wedge * 0.5);

    float2 folded = float2(cos(angle), sin(angle)) * radius;
    float pattern = 0.0;
    float scale = 2.4;
    for (int i = 0; i < 4; i++) {
        pattern += sin(folded.x * scale + flow * 0.5) * cos(folded.y * scale - flow * 0.37) / scale;
        scale *= 1.9;
    }

    float intensity = clamp(0.5 + pattern * 1.6, 0.0, 1.0);
    half3 colour = mix(tintA, tintB, half(intensity));
    float falloff = smoothstep(1.05, 0.15, radius);
    float lit = intensity * falloff * ambientLight(time);
    return half4(colour * half(lit), 1.0h);
}

// ---------------------------------------------------------------- aurora
// Layered vertical curtains sheared by noise, drifting like polar light.
[[ stitchable ]] half4 wlAurora(float2 position, half4 current,
                                float2 size, float time, float flow,
                                half3 tintA, half3 tintB, float3 music) {
    float2 uv = position / size;
    float glow = 0.0;

    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float phase = flow * (0.16 + fi * 0.045) + fi * 2.1;
        // Each curtain is a horizontal ribbon warped by stacked sines.
        float centre = 0.5
            + sin(uv.x * 2.3 + phase) * 0.16
            + sin(uv.x * 5.1 - phase * 0.7) * 0.06
            + sin(uv.x * 3.2 + phase + fi) * music.x * 0.085
            + sin(uv.x * 6.0 - phase + fi) * music.y * 0.035;
        float thickness = 0.055 + 0.03 * sin(phase * 0.8) + music.x * 0.025;
        float band = thickness / (abs(uv.y - centre) + thickness * 0.55);
        glow += band * (0.35 + 0.25 * sin(phase));
    }

    glow = clamp(glow * 0.28, 0.0, 1.4) * ambientLight(time);
    half3 colour = mix(tintA, tintB, half(clamp(uv.y * 1.2, 0.0, 1.0)));
    return half4(colour * half(glow), 1.0h);
}

// --------------------------------------------------------------- fractal
// Animated Julia set: escape-flow iteration with a slowly orbiting seed.
[[ stitchable ]] half4 wlFractal(float2 position, half4 current,
                                 float2 size, float time, float flow,
                                 half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size) * 2.6;
    uv = rotate2(uv, flow * 0.05);

    float2 seed = float2(0.7885 * cos(flow * 0.12), 0.7885 * sin(flow * 0.17));
    float2 z = uv;
    int iterations = 0;
    const int maxIterations = 64;
    for (int i = 0; i < maxIterations; i++) {
        z = float2(z.x * z.x - z.y * z.y, 2.0 * z.x * z.y) + seed;
        if (dot(z, z) > 16.0) break;
        iterations++;
    }

    // Smooth the banding that raw iteration counts produce.
    float smoothed = float(iterations) + 1.0 - log2(max(log2(length(z)), 1.0));
    float t = clamp(smoothed / float(maxIterations), 0.0, 1.0);
    float shade = pow(t, 0.55);
    half3 colour = mix(tintA, tintB, half(shade));
    float lit = shade * 1.15 * ambientLight(time);
    return half4(colour * half(lit), 1.0h);
}

// ---------------------------------------------------------------- liquid
// Metaballs: overlapping fields summed into a single flowing surface.
[[ stitchable ]] half4 wlLiquid(float2 position, half4 current,
                                float2 size, float time, float flow,
                                half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float field = 0.0;

    for (int i = 0; i < 7; i++) {
        float fi = float(i);
        float2 centre = float2(
            sin(flow * (0.21 + fi * 0.031) + fi * 1.7) * 0.62,
            cos(flow * (0.17 + fi * 0.027) + fi * 2.3) * 0.44
        );
        float radius = 0.16 + 0.07 * sin(flow * 0.3 + fi);
        field += radius * radius / max(dot(uv - centre, uv - centre), 0.0006);
    }

    // Threshold the summed field so the blobs fuse and separate.
    // A hit lowers the threshold, so the blobs visibly expand and merge.
    float threshold = 1.1;
    float surface = smoothstep(threshold, 3.4, field);
    float rim = smoothstep(3.4, 6.5, field);
    half3 colour = mix(tintA, tintB, half(rim));
    float lit = surface * 0.95 * ambientLight(time);
    return half4(colour * half(lit), 1.0h);
}

// ---------------------------------------------------------------- warp
// Domain-warped noise: a field displaced by another copy of itself, giving
// slow marbled turbulence.
[[ stitchable ]] half4 wlWarp(float2 position, half4 current,
                              float2 size, float time, float flow,
                              half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size) * 1.8;

    float2 q = float2(
        sin(uv.x * 1.3 + flow * 0.21) + cos(uv.y * 1.7 - flow * 0.13),
        cos(uv.x * 1.9 - flow * 0.17) + sin(uv.y * 1.1 + flow * 0.23)
    );
    float2 r = float2(
        sin(uv.x * 2.1 + q.y * 1.4 + flow * 0.11),
        cos(uv.y * 2.3 + q.x * 1.2 - flow * 0.09)
    );
    float value = 0.5 + 0.5 * sin(uv.x * 1.1 + r.x * 2.2 + flow * 0.15)
                      * cos(uv.y * 1.3 + r.y * 1.8 - flow * 0.12);

    float grain = hash21(floor(position * 0.5)) * 0.03;
    half3 colour = mix(tintA, tintB, half(clamp(value, 0.0, 1.0)));
    float lit = (0.45 + 0.65 * value + grain) * ambientLight(time);
    return half4(colour * half(lit), 1.0h);
}

// ============================================================ additional

static float fbmNoise(float2 p) {
    float total = 0.0, amplitude = 0.5;
    for (int i = 0; i < 5; i++) {
        float2 cell = floor(p);
        float2 f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        float a = hash21(cell);
        float b = hash21(cell + float2(1.0, 0.0));
        float c = hash21(cell + float2(0.0, 1.0));
        float d = hash21(cell + float2(1.0, 1.0));
        total += amplitude * mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
        p *= 2.02;
        amplitude *= 0.5;
    }
    return total;
}

// ---------------------------------------------------------------- nebula
// Layered fractal noise, drifting like interstellar cloud.
[[ stitchable ]] half4 wlNebula(float2 position, half4 current,
                                float2 size, float time, float flow,
                                half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size) * 2.6;
    // Warping the sample point by another noise field gives the billowing.
    float2 warp = float2(fbmNoise(uv + flow * 0.035), fbmNoise(uv.yx - flow * 0.028));
    float density = fbmNoise(uv * 1.4 + warp * 2.1 + flow * 0.02);
    float shaped = smoothstep(0.28, 0.86, density);

    half3 colour = mix(tintA, tintB, half(shaped));
    float lit = (0.22 + shaped * 0.95) * ambientLight(time);
    return half4(colour * half(lit), 1.0h);
}

// --------------------------------------------------------------- voronoi
// Drifting cell field; the seams between cells carry the light.
[[ stitchable ]] half4 wlVoronoi(float2 position, half4 current,
                                 float2 size, float time, float flow,
                                 half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size) * 4.2;
    float2 cell = floor(uv);
    float nearest = 10.0, second = 10.0;

    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float2 neighbour = cell + float2(float(x), float(y));
            float2 seed = float2(hash21(neighbour), hash21(neighbour + 41.7));
            // Each seed orbits its own cell so the mosaic keeps shifting.
            float2 point = neighbour + 0.5 + 0.42 * sin(flow * 0.32 + 6.28 * seed);
            float distance = length(point - uv);
            if (distance < nearest) { second = nearest; nearest = distance; }
            else if (distance < second) { second = distance; }
        }
    }

    // The gap between the two closest seeds is the cell border.
    float edge = smoothstep(0.0, 0.42, second - nearest);
    float glow = 1.0 - edge;
    half3 colour = mix(tintA, tintB, half(clamp(nearest * 0.9, 0.0, 1.0)));
    float lit = (0.16 + glow * 0.95) * ambientLight(time);
    return half4(colour * half(lit), 1.0h);
}

// ------------------------------------------------------------------ orbs
// Soft glowing spheres drifting at different depths.
[[ stitchable ]] half4 wlOrbs(float2 position, half4 current,
                              float2 size, float time, float flow,
                              half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float light = 0.0;
    float tintMix = 0.0;

    for (int i = 0; i < 9; i++) {
        float fi = float(i);
        float depth = 0.4 + hash21(float2(fi, 3.1)) * 0.9;
        float2 centre = float2(
            sin(flow * (0.13 + fi * 0.021) + fi * 2.4) * 0.72,
            cos(flow * (0.11 + fi * 0.019) + fi * 1.6) * 0.5
        );
        float radius = (0.05 + hash21(float2(fi, 7.7)) * 0.11) * depth;
        float distance = length(uv - centre);
        // Inverse-square falloff reads as a genuine light source.
        float contribution = radius * radius / max(distance * distance, 0.0008);
        light += contribution;
        tintMix += contribution * hash21(float2(fi, 11.3));
    }

    float shaped = clamp(light * 0.5, 0.0, 1.6);
    half3 colour = mix(tintA, tintB, half(clamp(tintMix / max(light, 0.001), 0.0, 1.0)));
    float lit = shaped * ambientLight(time);
    return half4(colour * half(lit), 1.0h);
}

// ------------------------------------------------------------------ silk
// Stacked flowing ribbons, like light across folded fabric.
[[ stitchable ]] half4 wlSilk(float2 position, half4 current,
                              float2 size, float time, float flow,
                              half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float sheen = 0.0;

    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float phase = flow * (0.19 + fi * 0.028) + fi * 1.9;
        float fold = sin(uv.x * (1.7 + fi * 0.5) + phase)
                   * cos(uv.x * (0.9 + fi * 0.3) - phase * 0.6) * 0.24;
        float band = abs(uv.y - fold + (fi - 2.5) * 0.14);
        // Thin, bright highlight along each fold.
        sheen += 0.018 / (band + 0.022);
    }

    float shaped = clamp(sheen * 0.30, 0.0, 1.5);
    half3 colour = mix(tintA, tintB, half(clamp(uv.y + 0.5, 0.0, 1.0)));
    float lit = shaped * ambientLight(time);
    return half4(colour * half(lit), 1.0h);
}

// ================================================== raymarched 3D effects
//
// These march a ray through a signed-distance field, estimate a surface
// normal by sampling the field around the hit, and shade it. That is what
// separates them from the 2D pieces above: there is real geometry with
// depth, silhouettes and lighting rather than a pattern painted flat.

/// Shared shading: a key light plus a rim, tinted by the album.
static half4 shadeSurface(float3 normal, float3 rayDir, float depth,
                          half3 tintA, half3 tintB, float time) {
    float3 key = normalize(float3(0.6, 0.8, -0.5));
    float diffuse = max(dot(normal, key), 0.0);
    float rim = pow(1.0 - max(dot(normal, -rayDir), 0.0), 2.5);
    float fog = exp(-depth * 0.055);

    half3 colour = mix(tintA, tintB, half(clamp(diffuse, 0.0, 1.0)));
    float intensity = (0.16 + diffuse * 0.75 + rim * 0.55) * fog * ambientLight(time);
    return half4(colour * half(intensity), 1.0h);
}

// ---------------------------------------------------------------- waves
static float waveField(float3 p, float flow) {
    // Distance to an animated heightfield, approximated by the vertical gap.
    float h = sin(p.x * 0.9 + flow * 0.7) * 0.34
            + sin(p.z * 1.3 - flow * 0.5) * 0.26
            + sin((p.x + p.z) * 0.6 + flow * 0.3) * 0.18;
    return (p.y - h) * 0.62;
}

[[ stitchable ]] half4 wlWaves(float2 position, half4 current,
                               float2 size, float time, float flow,
                               half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float3 origin = float3(0, 1.5, -4.0 + flow * 0.6);
    float3 dir = normalize(float3(uv, 1.0));

    float travelled = 0.0;
    for (int i = 0; i < 56; i++) {
        float d = waveField(origin + dir * travelled, flow);
        if (d < 0.004 || travelled > 24.0) break;
        travelled += d;
    }
    if (travelled > 24.0) return half4(0, 0, 0, 1);

    float3 hit = origin + dir * travelled;
    // Differentiating the height sum by hand costs three cosines; estimating
    // the same normal by sampling costs six more evaluations of the field.
    float cross = cos((hit.x + hit.z) * 0.6 + flow * 0.3) * 0.6 * 0.18;
    float dx = cos(hit.x * 0.9 + flow * 0.7) * 0.9 * 0.34 + cross;
    float dz = cos(hit.z * 1.3 - flow * 0.5) * 1.3 * 0.26 + cross;
    float3 normal = normalize(float3(-dx, 1.0, -dz));
    return shadeSurface(normal, dir, travelled, tintA, tintB, time);
}

// ---------------------------------------------------------------- helix
static float helixField(float3 p, float flow) {
    float best = 10.0;
    for (int strand = 0; strand < 2; strand++) {
        float offset = float(strand) * 3.14159;
        float angle = p.z * 0.9 + flow * 0.5 + offset;
        float2 centre = float2(cos(angle), sin(angle)) * 0.85;
        best = min(best, length(p.xy - centre) - 0.17);
    }
    return best;
}

[[ stitchable ]] half4 wlHelix(float2 position, half4 current,
                               float2 size, float time, float flow,
                               half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float3 origin = float3(0, 0, -4.2);
    float3 dir = normalize(float3(uv, 1.0));

    float travelled = 0.0;
    for (int i = 0; i < 52; i++) {
        float d = helixField(origin + dir * travelled, flow);
        if (d < 0.003 || travelled > 20.0) break;
        travelled += d * 0.85;
    }
    if (travelled > 20.0) return half4(0, 0, 0, 1);

    float3 hit = origin + dir * travelled;
    // Pick the strand actually hit, then take its normal analytically: the
    // radial offset with the strand's own axis projected out. Sampling the
    // field six times would give the same vector for far more work.
    float a0 = hit.z * 0.9 + flow * 0.5;
    float2 c0 = float2(cos(a0), sin(a0)) * 0.85;
    float2 c1 = -c0;
    float2 centre = length(hit.xy - c0) < length(hit.xy - c1) ? c0 : c1;
    float3 axis = normalize(float3(-centre.y * 0.9, centre.x * 0.9, 1.0));
    float3 radial = float3(hit.xy - centre, 0.0);
    float3 normal = normalize(radial - axis * dot(radial, axis));
    return shadeSurface(normal, dir, travelled, tintA, tintB, time);
}


// ===================================================== analytic 3D effects
//
// Real perspective and depth without marching a ray. A plane or a sphere can
// be intersected in closed form -- one solve, and the surface normal falls
// out of the algebra instead of costing six extra field samples. That is the
// whole difference from the two marched pieces above: the same sense of
// space for a small fraction of the per-pixel cost, which is what keeps
// these smooth on integrated GPUs.

/// Horizon-to-zenith wash, so distance falls off into colour rather than
/// into dead black.
static half3 skyWash(float3 dir, half3 tintA, half3 tintB, float lift) {
    float h = clamp(dir.y * 0.5 + 0.5, 0.0, 1.0);
    return mix(tintB * half(0.30), tintA * half(0.13), half(h)) * half(lift);
}

/// Ray/plane in closed form. Negative when the ray never reaches it.
static float planeHit(float3 origin, float3 dir, float height) {
    if (abs(dir.y) < 1e-4) return -1.0;
    float t = (height - origin.y) / dir.y;
    return t > 0.0 ? t : -1.0;
}

/// Ray/sphere in closed form: the near root of the quadratic, or -1.
static float sphereHit(float3 origin, float3 dir, float3 centre, float radius) {
    float3 oc = origin - centre;
    float b = dot(oc, dir);
    float c = dot(oc, oc) - radius * radius;
    float disc = b * b - c;
    if (disc < 0.0) return -1.0;
    float t = -b - sqrt(disc);
    return t > 0.0 ? t : -1.0;
}

/// Distance haze towards the sky colour.
static half3 haze(half3 colour, half3 sky, float depth, float density) {
    return mix(colour, sky, half(1.0 - exp(-depth * density)));
}

/// Two-octave value noise for pieces that want texture but not the full
/// five-octave fbm.
static float softNoise(float2 p) {
    float2 cell = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(cell), b = hash21(cell + float2(1, 0));
    float c = hash21(cell + float2(0, 1)), d = hash21(cell + float2(1, 1));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

/// Lambert key light plus rim, shared by the closed-form surfaces.
static half3 litSurface(float3 normal, float3 dir, half3 tintA, half3 tintB, float lift) {
    float3 key = normalize(float3(0.45, 0.75, -0.55));
    float diffuse = max(dot(normal, key), 0.0);
    float rim = pow(1.0 - max(dot(normal, -dir), 0.0), 2.5);
    half3 colour = mix(tintB, tintA, half(diffuse));
    return colour * half((0.17 + diffuse * 0.70 + rim * 0.45) * lift);
}

// ---------------------------------------------------------------- ripple
// A lit water surface. The plane is still one solve; all the interest is in
// the height field laid over it -- three circular wave trains from separate
// origins, plus a long directional 0.0 underneath so the water has a set
// rather than looking like a pond. Because the gradient of a sum of sines is
// just the sum of the derivatives, the normal is exact and costs a handful
// of cosines instead of a sampled estimate.
[[ stitchable ]] half4 wlRipple(float2 position, half4 current,
                                float2 size, float time, float flow,
                                half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float lift = ambientLight(time);
    float3 dir = normalize(float3(uv.x, uv.y + 0.30, 1.0));
    float3 origin = float3(0.0, 1.35, 0.0);

    // A sun in the sky, because the water needs something to glitter from.
    // Without a light source to reflect, a water shader is just a gradient.
    float3 sun = normalize(float3(0.22, 0.40, 1.0));
    float toSun = max(dot(dir, sun), 0.0);
    half3 sky = skyWash(dir, tintA, tintB, lift)
              + tintA * half(pow(toSun, 7.0) * 0.35 * lift)
              + half3(half(pow(toSun, 220.0) * 0.85 * lift));

    float t = planeHit(origin, dir, 0.0);
    if (t < 0.0) return half4(sky, 1.0h);

    float3 hit = origin + dir * t;
    float2 p = float2(hit.x, hit.z);
    // Detail has to fade with distance or the far water aliases into noise.
    // This is the cheap stand-in for choosing a mip level.
    float detail = 1.0 / (1.0 + t * 0.20);

    float2 grad = float2(0.0);
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float2 centre = float2(sin(fi * 2.4) * 3.4, 5.0 + fi * 2.8);
        float2 d = p - centre;
        float r = length(d) + 1e-4;
        float k = 2.0 + fi * 0.75;
        // d/dr of amp*sin(kr - wt), pushed back out along the radius.
        float slope = (0.060 - fi * 0.013) * detail * k
                    * cos(r * k - flow * (1.05 + fi * 0.28)) * exp(-r * 0.11);
        grad += d / r * slope;
    }
    float2 set = float2(0.82, 0.57);
    grad += set * 0.05 * detail * cos(dot(p, set) * 0.75 - flow * 0.45);

    float3 normal = normalize(float3(-grad.x, 1.0, -grad.y));
    float3 view = -dir;

    // Blinn-Phong. The halfway vector is what draws the long glitter streak
    // across the water instead of one round hotspot.
    float3 halfway = normalize(sun + view);
    float facing = max(dot(normal, halfway), 0.0);
    float glitter = pow(facing, 110.0);
    float sheen = pow(facing, 16.0) * 0.16;

    // Fresnel: water at a grazing angle is a mirror, water underfoot is not.
    // This is most of what makes a surface read as wet.
    float fresnel = 0.03 + 0.97 * pow(1.0 - max(dot(normal, view), 0.0), 5.0);
    half3 depths = tintB * half(0.24 * lift);
    half3 mirrored = mix(tintB * half(0.5), tintA, half(0.65)) * half(0.9 * lift);

    half3 colour = mix(depths, mirrored, half(fresnel))
                 + half3(half((glitter + sheen) * lift));
    colour = haze(colour, sky, t, 0.055);
    return half4(colour, 1.0h);
}

// ---------------------------------------------------------------- mirror
// A polished floor: the reflected ray is one `reflect()`, and what it
// returns is the sky, so the reflection costs a wash lookup rather than a
// second trace.
[[ stitchable ]] half4 wlMirror(float2 position, half4 current,
                                float2 size, float time, float flow,
                                half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float lift = ambientLight(time);
    float3 dir = normalize(float3(uv.x, uv.y + 0.05, 1.0));
    float3 origin = float3(0.0, 0.9, 0.0);

    float bands = 0.5 + 0.5 * sin(dir.y * 7.0 - flow * 0.35) * exp(-abs(dir.y) * 1.4);
    half3 sky = skyWash(dir, tintA, tintB, lift) + mix(tintA, tintB, half(bands)) * half(bands * 0.42 * lift);

    float t = planeHit(origin, dir, 0.0);
    if (t < 0.0) return half4(sky, 1.0h);

    float3 hit = origin + dir * t;
    float wobble = sin(hit.z * 1.6 + flow * 0.8) * 0.02 + sin(hit.x * 2.1 - flow * 0.5) * 0.015;
    float3 normal = normalize(float3(wobble, 1.0, wobble * 0.6));
    float3 bounce = reflect(dir, normal);
    float rippled = 0.5 + 0.5 * sin(bounce.y * 7.0 - flow * 0.35) * exp(-abs(bounce.y) * 1.4);

    half3 colour = mix(tintB * half(0.35), tintA, half(rippled)) * half(rippled * 0.85 * lift);
    // Fresnel: a glancing ray reflects most, a steep one drinks the floor.
    float fresnel = pow(1.0 - max(-dir.y, 0.0), 4.0);
    colour = mix(colour * half(0.35), colour, half(fresnel));
    colour = haze(colour, sky, t, 0.05);
    return half4(colour, 1.0h);
}

// -------------------------------------------------------------- wormhole
// Circular tunnel with the twist applied as a function of depth, so the
// walls appear to spiral away from the camera.
[[ stitchable ]] half4 wlWormhole(float2 position, half4 current,
                                  float2 size, float time, float flow,
                                  half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size) * 2.0;
    float lift = ambientLight(time);
    float r = max(length(uv), 1e-3);
    float depth = 1.0 / r + flow * 0.6;
    float around = atan2(uv.y, uv.x) * 0.15915494 + depth * 0.10;

    float strands = 0.5 + 0.5 * sin(around * 25.1327 + depth * 3.0);
    float rings = 0.5 + 0.5 * sin(depth * 12.0);
    float pattern = strands * 0.55 + rings * 0.35;

    half3 colour = mix(tintB, tintA, half(strands));
    float near = clamp(r * 1.5, 0.0, 1.0);
    float intensity = (0.08 + pattern * 0.95) * near * lift;
    return half4(colour * half(intensity), 1.0h);
}

// ----------------------------------------------------------------- rings
// Concentric rings marching toward the camera. Each one's screen radius is
// its true radius over its depth -- the projection is the whole effect.
[[ stitchable ]] half4 wlRings(float2 position, half4 current,
                               float2 size, float time, float flow,
                               half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float lift = ambientLight(time);
    float r = length(uv);
    float glow = 0.0;

    for (int i = 0; i < 9; i++) {
        // Each ring recycles through depth on its own offset.
        float z = fract(flow * 0.06 + float(i) * 0.1111) * 5.0 + 0.28;
        float radius = 1.15 / z;
        float band = exp(-abs(r - radius) * (55.0 / (1.0 + z)));
        glow += band * (1.0 - z * 0.18);
    }

    half3 colour = mix(tintB, tintA, half(clamp(r * 1.4, 0.0, 1.0)));
    float intensity = clamp(glow, 0.0, 1.6) * 0.7 * lift;
    return half4(colour * half(intensity), 1.0h);
}

// ---------------------------------------------------------------- vortex
// A spiral drain: radius and angle in one term, depth-faded toward the eye.
[[ stitchable ]] half4 wlVortex(float2 position, half4 current,
                                float2 size, float time, float flow,
                                half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float lift = ambientLight(time);
    float r = max(length(uv), 1e-3);
    float around = atan2(uv.y, uv.x);
    // log(r) makes the spiral self-similar, so it never visibly repeats.
    float spiral = sin(around * 3.0 + log(r) * 5.0 - flow * 0.9);
    float arms = 0.5 + 0.5 * spiral;

    float core = exp(-r * 3.4);
    half3 colour = mix(tintB, tintA, half(arms));
    float intensity = (arms * 0.62 * smoothstep(0.0, 0.35, r) + core * 0.85) * lift;
    return half4(colour * half(intensity), 1.0h);
}

// ----------------------------------------------------------------- orbit
// Five genuine spheres, each solved with the quadratic. Real silhouettes and
// real normals, at five intersection tests per pixel instead of a march.
[[ stitchable ]] half4 wlOrbit(float2 position, half4 current,
                               float2 size, float time, float flow,
                               half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float lift = ambientLight(time);
    float3 dir = normalize(float3(uv, 1.3));
    float3 origin = float3(0.0, 0.0, -5.0);
    half3 sky = skyWash(dir, tintA, tintB, lift);

    float nearest = 1e9;
    float3 normal = float3(0, 1, 0);
    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float a = flow * 0.32 + fi * 1.2566;
        float3 centre = float3(cos(a) * 1.9, sin(a * 1.3) * 0.8, sin(a) * 1.9);
        float radius = 0.44 + 0.09 * sin(flow * 0.6 + fi);
        float t = sphereHit(origin, dir, centre, radius);
        if (t > 0.0 && t < nearest) {
            nearest = t;
            normal = ((origin + dir * t) - centre) / radius;
        }
    }
    if (nearest > 1e8) return half4(sky, 1.0h);

    half3 colour = haze(litSurface(normal, dir, tintA, tintB, lift), sky, nearest, 0.045);
    return half4(colour, 1.0h);
}

// --------------------------------------------------------------- bubbles
// Glass spheres. The shell is Fresnel only -- bright at the silhouette,
// clear through the middle -- which is why they read as hollow without any
// refraction being traced.
[[ stitchable ]] half4 wlBubbles(float2 position, half4 current,
                                 float2 size, float time, float flow,
                                 half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float lift = ambientLight(time);
    float3 dir = normalize(float3(uv, 1.4));
    float3 origin = float3(0.0, 0.0, -4.5);
    half3 colour = skyWash(dir, tintA, tintB, lift);

    for (int i = 0; i < 7; i++) {
        float fi = float(i);
        float3 centre = float3(
            sin(fi * 2.1 + flow * 0.16) * 1.9,
            fract(hash21(float2(fi, 4.0)) + flow * 0.045) * 4.0 - 2.0,
            sin(fi * 1.3) * 1.4
        );
        float radius = 0.30 + hash21(float2(fi, 9.0)) * 0.34;
        float t = sphereHit(origin, dir, centre, radius);
        if (t < 0.0) continue;
        float3 normal = ((origin + dir * t) - centre) / radius;
        float fresnel = pow(1.0 - max(dot(normal, -dir), 0.0), 3.0);
        float sheen = pow(max(dot(normal, normalize(float3(0.5, 0.8, -0.4))), 0.0), 32.0);
        colour += mix(tintA, tintB, half(fract(fi * 0.37))) * half((fresnel * 0.75 + sheen * 0.6) * lift);
    }
    return half4(colour, 1.0h);
}

// ---------------------------------------------------------------- galaxy
// Logarithmic spiral arms seen at a tilt. Squashing y before taking the
// radius is what turns a face-on disc into one lying in perspective.
[[ stitchable ]] half4 wlGalaxy(float2 position, half4 current,
                                float2 size, float time, float flow,
                                half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float2 disc = float2(uv.x, uv.y / 0.42);   // the tilt
    float lift = ambientLight(time);
    float r = max(length(disc), 1e-3);
    float around = atan2(disc.y, disc.x);

    float arms = 0.5 + 0.5 * sin(around * 2.0 + log(r) * 4.2 - flow * 0.32);
    arms *= smoothstep(1.5, 0.25, r);
    float grain = softNoise(disc * 5.0 + flow * 0.05) * 0.35 + 0.65;
    float core = exp(-r * 4.5);

    half3 colour = mix(tintB, tintA, half(arms));
    float intensity = (arms * grain * 0.7 + core * 1.1) * lift;
    return half4(colour * half(intensity), 1.0h);
}

// ---------------------------------------------------------------- strata
// Parallax layers: each sits at its own depth and scrolls at a rate
// proportional to 1/depth, which is the same relationship that makes distant
// scenery crawl past a car window.
[[ stitchable ]] half4 wlStrata(float2 position, half4 current,
                                float2 size, float time, float flow,
                                half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float lift = ambientLight(time);
    half3 colour = mix(tintB * half(0.28), tintA * half(0.08), half(uv.y + 0.5)) * half(lift);

    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float depth = 1.0 + fi * 0.9;
        float scroll = flow * (0.20 / depth);
        float ridge = sin(uv.x * (1.4 + fi * 0.35) + scroll) * 0.09
                    + sin(uv.x * (3.1 - fi * 0.2) - scroll * 1.6) * 0.045;
        float top = -0.32 + fi * 0.085 + ridge;
        float mask = smoothstep(top + 0.012, top - 0.012, uv.y);
        half3 band = mix(tintA, tintB, half(fi / 5.0)) * half((1.0 - fi * 0.13) * lift);
        colour = mix(colour, band, half(mask * 0.85));
    }
    return half4(colour, 1.0h);
}

// ---------------------------------------------------------------- clouds
// Three noise layers at different depths, offset against each other. Kept to
// two octaves apiece -- the full fbm is five, and at three layers that would
// be fifteen octaves a pixel for no visible gain.
[[ stitchable ]] half4 wlClouds(float2 position, half4 current,
                                float2 size, float time, float flow,
                                half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float lift = ambientLight(time);
    half3 colour = mix(tintB * half(0.30), tintA * half(0.10), half(uv.y + 0.5)) * half(lift);

    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float depth = 1.0 + fi * 1.2;
        float2 p = uv * (2.2 + fi * 1.5) + float2(flow * (0.14 / depth), -fi * 3.7);
        float n = softNoise(p) * 0.65 + softNoise(p * 2.3 + 11.0) * 0.35;
        float body = smoothstep(0.48, 0.78, n) * (1.0 - fi * 0.22);
        colour += mix(tintA, tintB, half(fi * 0.4)) * half(body * 0.55 * lift);
    }
    return half4(colour, 1.0h);
}

// -------------------------------------------------------------- curtains
// Aurora sheets standing at different distances. The vertical falloff plus
// horizontal drift is what makes them hang rather than lie flat.
[[ stitchable ]] half4 wlCurtains(float2 position, half4 current,
                                  float2 size, float time, float flow,
                                  half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float lift = ambientLight(time);
    half3 colour = tintB * half(0.07 * lift);

    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float depth = 1.0 + fi * 0.7;
        float sway = sin(uv.x * (2.2 + fi * 0.6) + flow * (0.34 / depth) + fi * 2.0) * 0.16;
        float centre = -0.05 + fi * 0.04 + sway;
        float sheet = exp(-abs(uv.y - centre) * (7.0 + fi * 2.2));
        // Vertical striations, so the sheet has grain instead of being a
        // smooth smear.
        float grain = 0.65 + 0.35 * sin(uv.x * 30.0 + flow * 0.5 + fi * 3.1);
        colour += mix(tintA, tintB, half(fi / 4.0)) * half(sheet * grain * (0.75 / depth) * lift);
    }
    return half4(colour, 1.0h);
}

// --------------------------------------------------------------- ribbons
// Sine bands whose thickness and brightness both scale with 1/depth, which
// is enough to make them stack away from the eye.
[[ stitchable ]] half4 wlRibbons(float2 position, half4 current,
                                 float2 size, float time, float flow,
                                 half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float lift = ambientLight(time);
    half3 colour = tintB * half(0.06 * lift);

    for (int i = 0; i < 7; i++) {
        float fi = float(i);
        float depth = 0.6 + fi * 0.45;
        float wave = sin(uv.x * (1.8 / depth) * 2.4 + flow * (0.5 / depth) + fi) * (0.30 / depth);
        float thickness = 0.020 + 0.030 / depth;
        float band = smoothstep(thickness, 0.0, abs(uv.y - wave - (fi - 3.0) * 0.055));
        colour += mix(tintA, tintB, half(fi / 6.0)) * half(band * (0.9 / depth) * lift);
    }
    return half4(colour, 1.0h);
}

// ----------------------------------------------------------------- prism
// One refraction, done honestly: the three channels are offset by different
// amounts because they bend by different amounts, which is where the fringe
// colour comes from.
[[ stitchable ]] half4 wlPrism(float2 position, half4 current,
                               float2 size, float time, float flow,
                               half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float lift = ambientLight(time);
    float2 p = rotate2(uv, flow * 0.05);
    float spread = 0.055;

    half3 colour = half3(0.0);
    for (int c = 0; c < 3; c++) {
        float shift = (float(c) - 1.0) * spread;
        float fan = sin((p.x + shift) * 6.0 + p.y * 2.0 + flow * 0.28);
        float band = smoothstep(0.35, 0.95, fan) * exp(-abs(p.y) * 1.1);
        half3 channel = c == 0 ? half3(1.0, 0.25, 0.25)
                     : c == 1 ? half3(0.25, 1.0, 0.45)
                              : half3(0.35, 0.4, 1.0);
        colour += channel * half(band * 0.45);
    }
    // Pulled back toward the album so it tints rather than going full rainbow.
    colour = mix(colour, mix(tintA, tintB, half(0.5)) * half(length(float3(colour)) * 0.6), half(0.55));
    return half4(colour * half(lift), 1.0h);
}


// ----------------------------------------------------- shared fluid field
static float ambientField(float2 p, float flow) {
    float2 q = p + float2(sin(p.y * 2.3 + flow * 0.13), cos(p.x * 1.9 - flow * 0.11)) * 0.24;
    float f = sin(q.x * 2.1 + q.y * 1.8 + flow * 0.17);
    f += 0.52 * sin(q.y * 3.8 - q.x * 1.2 - flow * 0.12 + f * 0.65);
    f += 0.24 * sin(q.x * 7.0 + q.y * 5.1 + flow * 0.08);
    return f / 1.76;
}

// --------------------------------------------------------------- tidal
[[ stitchable ]] half4 wlTidal(float2 position, half4 current,
    float2 size, float time, float flow, half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float field = ambientField(uv * 1.8, flow);
    float contour = 0.5 + 0.5 * sin(field * 3.8 + flow * 0.035);
    float body = smoothstep(0.18, 0.92, contour);
    float filament = exp(-pow(abs(contour - 0.61) * 10.0, 2.0));
    half3 colour = mix(tintA * half(0.16), tintB * half(0.46), half(body));
    colour += mix(tintA, tintB, half(0.28)) * half(filament * 0.13);
    float veil = 0.86 + 0.14 * sin(uv.y * 1.2 + time * 0.07);
    float vignette = max(0.32, 1.0 - dot(uv * float2(0.32, 0.7), uv * float2(0.32, 0.7)));
    return half4(colour * half(veil * vignette * 0.94), 1.0h);
}

// --------------------------------------------------------- light trails
[[ stitchable ]] half4 wlLightTrails(float2 position, half4 current,
    float2 size, float time, float flow, half3 tintA, half3 tintB) {
    float2 uv = uvCentered(position, size);
    float fog = 0.5 + 0.5 * ambientField(uv * 2.3, flow * 0.75);
    half3 colour = mix(tintA, tintB, half(fog)) * half(0.07 + pow(fog, 2.0) * 0.19);
    float2 p = rotate2(uv, 0.55);
    for (int i = 0; i < 3; i++) {
        float lane = float(i) - 1.0;
        float curve = lane * 0.17 + sin(p.x * 1.4 + flow * 0.18 + float(i)) * 0.095;
        curve += sin(p.x * 3.3 - flow * 0.12 + lane) * 0.027;
        float distance = abs(p.y - curve);
        float width = 0.0022;
        float core = exp(-pow(distance / width, 2.0));
        float halo = exp(-distance * 43.0) * 0.25;
        float head = fract(flow * 0.09 + float(i) * 0.29) * 6.0 - 3.0;
        float tail = exp(-max(0.0, head - p.x) * 3.0) * step(p.x, head);
        float travel = 0.16 + 0.84 * tail;
        float tip = exp(-pow((p.x - head) / 0.012, 2.0) - pow(distance / 0.006, 2.0));
        half3 ink = mix(tintA, tintB, half(float(i) / 2.0));
        ink = mix(ink, half3(1.0), half(0.10));
        colour += ink * half(((core + halo) * travel + tip * 0.22) * 0.53);
    }
    float2 grid = uv * 18.0 + float2(flow * 0.13, -flow * 0.08);
    float2 cell = floor(grid), local = fract(grid) - 0.5;
    float star = exp(-dot(local, local) * 105.0) * step(0.955, hash21(cell));
    colour += mix(tintA, tintB, half(0.5)) * half(star * 0.055);
    return half4(colour * half(0.96), 1.0h);
}

// ======================================================= direct rendering
// The same effects drawn by Lunalyr's own Metal view instead of SwiftUI's
// `colorEffect`, so the wallpaper renders at a bounded pixel budget and is
// upscaled, rather than shading every Retina pixel. The album tint (formerly
// a `.color` blend layer) and colour richness (a `.saturation` pass) are
// applied here, in the same pass. Each fragment calls its effect directly;
// the effect is linked into the pipeline as a private function.

struct WLBackgroundVertex { float4 position [[position]]; };

vertex WLBackgroundVertex wlBackgroundVertex(uint vid [[vertex_id]]) {
    float2 corner = float2(float((vid << 1) & 2), float(vid & 2));
    WLBackgroundVertex out;
    out.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);
    return out;
}

struct WLBackgroundUniforms {
    float2 size;        // points, as SwiftUI passed them
    float2 pixelScale;  // drawable pixels per point
    float time;
    float flow;
    float vividness;
    float padding;
    float4 tintA;
    float4 tintB;
};

static float wlBlendLum(float3 c) { return dot(c, float3(0.3, 0.59, 0.11)); }

static float3 wlClipColor(float3 c) {
    float l = wlBlendLum(c);
    float n = min(c.r, min(c.g, c.b));
    float x = max(c.r, max(c.g, c.b));
    if (n < 0.0) c = l + (c - l) * l / max(l - n, 1e-5);
    if (x > 1.0) c = l + (c - l) * (1.0 - l) / max(x - l, 1e-5);
    return c;
}

static float3 wlEncodeSRGB(float3 l) {
    return select(1.055 * pow(l, float3(1.0 / 2.4)) - 0.055, l * 12.92, l <= 0.0031308);
}

static float3 wlFromOKLab(float3 c) {
    float l = c.x + 0.3963377774 * c.y + 0.2158037573 * c.z;
    float m = c.x - 0.1055613458 * c.y - 0.0638541728 * c.z;
    float s = c.x - 0.0894841775 * c.y - 1.2914855480 * c.z;
    l = l * l * l; m = m * m * m; s = s * s * s;
    float3 linear = float3( 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                           -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                           -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s);
    return wlEncodeSRGB(clamp(linear, 0.0, 1.0));
}

// The album gradient runs corner to corner, top-leading to bottom-trailing,
// through five evenly spaced stops -- the layer that used to sit on top.
// SwiftUI blends gradient stops perceptually, so the stops arrive in OKLab.
static float3 wlAlbumGradient(float2 position, float2 size, constant float4 *stops) {
    float t = clamp(dot(position, size) / max(dot(size, size), 1e-3), 0.0, 1.0) * 4.0;
    int index = min(int(t), 3);
    return wlFromOKLab(mix(stops[index].xyz, stops[index + 1].xyz, t - float(index)));
}

// `.color` blend: the gradient's hue and saturation, the effect's luminosity;
// then a luminance-preserving saturation for colour richness.
static half4 wlGrade(half4 effect, float2 position, constant WLBackgroundUniforms &u, constant float4 *stops) {
    float3 lit = clamp(float3(effect.rgb), 0.0, 1.0);
    float3 album = wlAlbumGradient(position, u.size, stops);
    float3 tinted = wlClipColor(album + (wlBlendLum(lit) - wlBlendLum(album)));
    float grey = dot(tinted, float3(0.2126, 0.7152, 0.0722));
    return half4(half3(clamp(mix(float3(grey), tinted, u.vividness), 0.0, 1.0)), 1.0h);
}

#define WL_BACKGROUND(effect) \
fragment half4 effect##Background(WLBackgroundVertex in [[stage_in]], \
                                  constant WLBackgroundUniforms &u [[buffer(0)]], \
                                  constant float4 *stops [[buffer(1)]]) { \
    float2 p = in.position.xy / u.pixelScale; \
    half4 c = effect(p, half4(0.0h, 0.0h, 0.0h, 1.0h), u.size, u.time, u.flow, \
                     half3(u.tintA.rgb), half3(u.tintB.rgb)); \
    return wlGrade(c, p, u, stops); \
}

WL_BACKGROUND(wlPlasma)
WL_BACKGROUND(wlKaleido)
WL_BACKGROUND(wlFractal)
WL_BACKGROUND(wlLiquid)
WL_BACKGROUND(wlWarp)
WL_BACKGROUND(wlNebula)
WL_BACKGROUND(wlVoronoi)
WL_BACKGROUND(wlOrbs)
WL_BACKGROUND(wlSilk)
WL_BACKGROUND(wlWaves)
WL_BACKGROUND(wlHelix)
WL_BACKGROUND(wlRipple)
WL_BACKGROUND(wlMirror)
WL_BACKGROUND(wlWormhole)
WL_BACKGROUND(wlRings)
WL_BACKGROUND(wlVortex)
WL_BACKGROUND(wlOrbit)
WL_BACKGROUND(wlBubbles)
WL_BACKGROUND(wlGalaxy)
WL_BACKGROUND(wlStrata)
WL_BACKGROUND(wlClouds)
WL_BACKGROUND(wlCurtains)
WL_BACKGROUND(wlRibbons)
WL_BACKGROUND(wlPrism)
WL_BACKGROUND(wlTidal)
WL_BACKGROUND(wlLightTrails)

// Ambient Aurora takes a music vector; the music response lives in the
// Aurora Curtains visualiser, so it is always silent here.
fragment half4 wlAuroraBackground(WLBackgroundVertex in [[stage_in]],
                                  constant WLBackgroundUniforms &u [[buffer(0)]],
                                  constant float4 *stops [[buffer(1)]]) {
    float2 p = in.position.xy / u.pixelScale;
    half4 c = wlAurora(p, half4(0.0h, 0.0h, 0.0h, 1.0h), u.size, u.time, u.flow,
                       half3(u.tintA.rgb), half3(u.tintB.rgb), float3(0.0));
    return wlGrade(c, p, u, stops);
}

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

/// The Book layout's paper, as a page of a printed book looks close up:
/// the cloudy formation of the pulp, fine fibres lying every which way, a
/// tooth and the odd speck. `origin` is where the
/// page's own origin is, `scale` its points to an em, so the texture
/// travels with the page.
[[ stitchable ]] half4 wlBookPaper(float2 position, half4 color, float2 origin, float scale, float4 turn, float2 move, float4 lean, float4 lens, float2 motion,
                                   texture2d<half> scan, float tile, float strength) {
    // Where on the sheet this is, the sheet being moved about on the stage
    // and leaning back from the camera just as its type does
    // (`wlBookSheetAt`): on a flat sheet the paper went by at one pace and
    // the lines at another.
    float2 on = float2(turn.x * position.x + turn.z * position.y, turn.y * position.x + turn.w * position.y) + move;
    float away = on.y - lean.x, flat = away / max(0.05, lean.w + away * lean.z);
    on = float2(lean.y + (on.x - lean.y) * max(0.2, 1.0 - flat * lean.z), lean.x + flat);
    float2 p = (on - origin) / max(scale, 1.0);
    // Formation: soft clouds at two sizes, broader than one scan.
    float clouds = (wlBookFbm(p * 0.22) - 0.5) + (wlBookFbm(p * 1.1 + 9.0) - 0.5) * 0.6;
    // The tooth, fibres and specks of a real sheet: a scan of paper
    // (`BookPaper.scan`, its grain stretched about mid-grey), mirrored
    // tile to tile so no seam shows, `tile` ems across.
    constexpr sampler mirror(address::mirrored_repeat, filter::linear);
    float2 size = float2(max(1.0, float(scan.get_width())), max(1.0, float(scan.get_height())));
    float2 uv = p / float2(tile, tile * size.y / size.x);
    float grain = float(scan.sample(mirror, uv).r) - 0.5;
    // Out of focus with the type (`lens`: the line in focus, the sharp band
    // about it, how fast it softens and the most it does, in points).
    float soft = min(lens.w, max(0.0, abs(position.y - lens.x) - lens.y) * lens.z);
    float smear = length(motion), both = max(soft, 0.5 * smear);
    if (both > 0.4) {
        // (And smeared with it, as the camera goes by.)
        float2 ems = 1.0 / max(scale, 1.0) / float2(tile, tile * size.y / size.x), reach = soft * ems, along = motion * ems;
        float sum = grain;
        for (int i = 0; i < 12; i++) {
            float angle = float(i) * 2.39996323;
            float2 off = sqrt((float(i) + 0.5) / 12.0) * reach * float2(cos(angle), sin(angle)) + (fract(float(i) * 0.6180340) - 0.5) * along;
            sum += float(scan.sample(mirror, uv + off).r) - 0.5;
        }
        // (A little of its tooth is left, as a photograph has.)
        grain = mix(grain, sum / 13.0, 0.88 * smoothstep(0.4, 3.0, both));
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
    // (`wlBookSettle` then has nine pixels' together.)
    const int taps = int(clamp(max(6.0 + 0.25 * radius / shift.z, 0.3 * smear / shift.z), 8.0, 48.0));
    float turn = 6.2831853 * fract(52.9829189 * fract(dot(floor(position), float2(0.06711056, 0.00583715))));
    float c, si = sincos(turn, c);
    float each = 1.0 / float(taps), out = radius * sqrt(each);
    float2 across = float2(c, -si) * out, down = float2(si, c) * out;
    // Where the pixel is on the leant page; round about it the lean is
    // taken as even, but for each line's own size (`wlBookSheetAt`).
    float2 q = float2(back.x * position.x + back.z * position.y, back.y * position.x + back.w * position.y) + shift.xy - float2(lean.y, lean.x);
    float under = 1.0 / max(0.05, lean.w + q.y * lean.z), flat = q.y * under, slope = lean.w * under * under;
    float top = rows.x - lean.x, less = 1.0 / rows.y, rest = 1.0 - lean.w;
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
                                    float softest, float smear, float pixel) {
    float distance = position.y - focusY;
    float radius = min(softest, max(0.0, abs(distance) - band) * (distance < 0 ? far : near));
    float much = smoothstep(1.2, 4.0, max(radius, 0.3 * smear) / pixel);
    half4 own = layer.sample(position);
    if (much <= 0.0) { return own; }
    // Three pixels each way, alike, in four reads: half way between two
    // of them, and on the third.
    const float2 at = float2(-0.5, 1.0) * pixel;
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

// MARK: - The book closing
//
// A Book page as the thick hardback it is of, closing on a desk: the page
// creases, the camera draws up over the desk, the pages turn over and the
// front board comes down on them and settles. Ray traced: two boards, a block
// of pages either side of the spine and the leaves in the air, lit by what
// lights the desk (`BookDesk`), which is a picture behind them.
// In the book's own space x is from the spine, y down the page, z up off the
// desk, in points at its size when shut.

constant int wlBits = 8;         // the flat bits a bent leaf is made of
constant float2 wlBoard = float2(412.0, 560.0);
constant float2 wlPage = float2(406.0, 552.0);
constant float wlThick = 9.0;    // a board
constant int wlDeskFloats = 30;

/// What lights a desk, from the middle of the shut book (`BookDesk.floats`):
/// its lamps and candles, the window and what is before it, and the room.
struct WLDesk {
    device const float *at;
    bool leaves() const { return at[0] > 0.5; }
    float3 window() const { return float3(at[1], at[2], at[3]); }
    float3 day() const { return float3(at[4], at[5], at[6]); }
    float3 room() const { return float3(at[7], at[8], at[9]); }
    float3 lamp(int i) const { return float3(at[10 + 6 * i], at[11 + 6 * i], at[12 + 6 * i]); }
    float3 lit(int i) const { return float3(at[13 + 6 * i], at[14 + 6 * i], at[15 + 6 * i]); }
};

static uint wlMix(uint x) { x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; x ^= x >> 16; return x; }
static float wlDeskHash(int a, int b, int c) { return float(wlMix(uint(a) * 73856093u ^ wlMix(uint(b) * 19349663u ^ wlMix(uint(c) * 83492791u)))) * 2.3283064365e-10; }
static float wlDeskNoise(float2 p, int s) {
    float2 i = floor(p), f = p - i;
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    int x = int(i.x), y = int(i.y);
    return mix(mix(wlDeskHash(x, y, s), wlDeskHash(x + 1, y, s), f.x), mix(wlDeskHash(x, y + 1, s), wlDeskHash(x + 1, y + 1, s), f.x), f.y);
}
static float2 wlTurned(float2 p, float a) { float c = cos(a), s = sin(a); return float2(c * p.x + s * p.y, -s * p.x + c * p.y); }

/// How much of the window's light reaches a point: its bars, or the branch
/// outside it, as they fall across the desk in its picture.
static float wlWindowLight(thread const WLDesk &desk, float3 p) {
    float3 l = desk.window();
    float2 u = wlTurned((p + l * ((1250.0 - p.z) / l.z)).xy - l.xy * (1250.0 / l.z), desk.leaves() ? 0.55 : -0.5);
    const float soft = 46.0;
    float2 pane = smoothstep(float2(760.0, 560.0) + soft, float2(760.0, 560.0) - soft, abs(u));
    float2 bar = abs(fract(u / float2(506.0, 560.0)) - 0.5) * float2(506.0, 560.0);
    float2 clear = 1.0 - 0.45 * smoothstep(float2(233.0, 260.0) - soft, float2(233.0, 260.0) + 20.0, bar);
    float light = pane.x * pane.y * clear.x * clear.y;
    if (desk.leaves()) {
        float2 b = u * 0.0075 + 3.0;
        float a = (0.5 * wlDeskNoise(b, 33) + 0.25 * wlDeskNoise(b * 2.03 + 17.3, 34) + 0.125 * wlDeskNoise((b * 2.03 + 17.3) * 2.03 + 17.3, 35) + 0.03) / 0.9375;
        light *= smoothstep(0.66, 0.46, a + 0.08);
    }
    return light;
}

/// The light on a face at a point of the desk (linear).
static float3 wlDeskLight(thread const WLDesk &desk, float3 p, float3 n) {
    float3 sum = desk.room() * mix(float3(0.62, 0.50, 0.38), float3(1.0), 0.5 + 0.5 * n.z);
    for (int i = 0; i < 3; i++) {
        float3 l = desk.lamp(i) - p;
        float dd = max(dot(l, l), 900.0);
        float3 near = desk.lit(i) / (dd * sqrt(dd));
        // What the desk itself gives back to faces that look down on it or along it.
        sum += near * max(dot(n, l), 0.0) + near * max(l.z, 0.0) * float3(0.30, 0.19, 0.11) * (1.0 - n.z);
    }
    float facing = dot(n, desk.window());
    if (facing > 0.0) { sum += desk.day() * facing * wlWindowLight(desk, p); }
    return sum;
}

/// What a camera makes of it, as in the desks' pictures.
static float3 wlFilm(float3 x) {
    x = saturate(x * (2.51 * x + 0.03) / (x * (2.43 * x + 0.59) + 0.14));
    return pow(x, float3(1.0 / 2.2));
}
static float3 wlLinear(half3 c) { return pow(float3(max(c, 0.0h)), float3(2.2)); }

/// The front board's face: `stamped` is its picture, whose alpha says where
/// it is foil. `p` and `n` as above, `v` to the eye.
static half3 wlBoardFace(half4 stamped, thread const WLDesk &desk, float3 p, float3 n, float3 v) {
    float foil = saturate(2.0 * (1.0 - float(stamped.a)));
    float3 colour = wlLinear(stamped.rgb / max(stamped.a, 0.01h)), light = wlDeskLight(desk, p, n);
    // Held back in full sun, so the player's words read on it.
    light /= 0.62 + dot(light, float3(0.30, 0.59, 0.11));
    float3 cloth = colour * light * 1.05;
    if (foil < 0.01) { return half3(wlFilm(cloth)); }
    // Foil gives back the lights themselves, spread by the weave under it.
    float3 shine = desk.room() * 0.7 + 0.22 * light;
    for (int i = 0; i < 3; i++) {
        float3 l = desk.lamp(i) - p;
        float dd = max(dot(l, l), 900.0), near = max(dot(n, normalize(normalize(l) + v)), 0.0);
        shine += desk.lit(i) / dd * (0.80 * pow(near, 9.0) + 2.6 * pow(near, 70.0));
    }
    float near = max(dot(n, normalize(desk.window() + v)), 0.0);
    shine += desk.day() * wlWindowLight(desk, p) * (0.7 * pow(near, 9.0) + 2.0 * pow(near, 60.0));
    return half3(wlFilm(mix(cloth, colour * shine * 1.5, foil)));
}

/// The edges of a board are rounded over, so they catch the light: which way
/// its face looks at `p` (from its spine's edge, and its middle).
static float2 wlBoardRound(float2 p) {
    float2 in = float2(min(p.x, wlBoard.x - p.x), wlBoard.y * 0.5 - abs(p.y));
    float2 bent = 0.85 * exp(-max(in, 0.0) / 2.6);
    return float2(p.x < wlBoard.x * 0.5 ? -bent.x : bent.x, p.y < 0.0 ? -bent.y : bent.y);
}

/// The board as it lies shut, for the player's card: the same light, the same eye.
[[ stitchable ]] half4 wlBookBoardLit(float2 position, half4 stamped, device const float *floats, int count) {
    if (count < wlDeskFloats + 4) { return stamped; }
    WLDesk desk = { floats };
    float3 p = float3(position - wlBoard * 0.5, floats[wlDeskFloats]), eye = float3(floats[wlDeskFloats + 1], floats[wlDeskFloats + 2], floats[wlDeskFloats + 3]);
    return half4(wlBoardFace(stamped, desk, p, normalize(float3(wlBoardRound(float2(position.x, p.y)), 1.0)), normalize(eye - p)), 1.0h);
}

/// How the book lies in this frame (`BookPose`, worked out in Swift).
struct WLBook {
    float2 stage;
    float zoomed, wide, crease;      // the stage's points to one of its points; a page's width
    float left, right;               // the pages lying either side
    float cover;                     // the front board's angle, pi open to 0 shut
    float2 hinge;                    // where it turns (x, z)
    float gone, landed;              // leaves that have left, and come down
    float shade, highest, lit;
    float type, close;               // how much smaller its type is; how far out the stage's page still shows
    int airborne;
    device const float *leaves;      // each: its number, then its curve (x, z)
};

static float wlHash1(float n) { return fract(sin(n * 127.1) * 43758.5453); }

/// Where a ray enters a box, and by which face; the distance is negative for a miss.
static float wlBoxHit(float3 o, float3 d, float3 lo, float3 hi, thread float3 &face) {
    float3 k = 1.0 / (d + select(float3(-1e-6), float3(1e-6), d >= 0.0));
    float3 a = (lo - o) * k, b = (hi - o) * k;
    float3 near = min(a, b), far = max(a, b);
    float t = max(near.x, max(near.y, near.z)), out = min(far.x, min(far.y, far.z));
    if (t > out || out < 0.0) { return -1.0; }
    face = near.x == t ? float3(-sign(d.x), 0, 0) : near.y == t ? float3(0, -sign(d.y), 0) : float3(0, 0, -sign(d.z));
    return t;
}

static float wlBoxEdge(float2 p, float2 lo, float2 hi, float round) {
    float2 middle = (lo + hi) * 0.5, half_ = max((hi - lo) * 0.5 - round, 0.0);
    float2 q = abs(p - middle) - half_;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - round;
}

/// Bookcloth near to: its threads, over and under.
static half3 wlWoven(half3 cloth, float2 p) {
    float2 q = p * 2.2;
    return cloth * half(1.0 + 0.16 * sin(q.x) * sin(q.y) + 0.10 * (wlDeskNoise(p * float2(0.9, 0.05), 71) + wlDeskNoise(p * float2(0.05, 0.9), 72) - 1.0));
}

/// The paper at either end of the book: the cloth's colour, paler, laid with
/// fine lines and a few fibres.
static half3 wlFlyleaf(half3 cloth, float2 p) {
    float laid = 0.030 * sin(p.y * 2.1) + 0.018 * smoothstep(0.93, 1.0, sin(p.x * 0.27));
    float pulp = wlDeskNoise(wlTurned(p, 0.6) * 0.035, 73) + 0.35 * wlDeskNoise(wlTurned(p, 1.1) * float2(0.5, 0.08), 74) - 0.67;
    return mix(cloth, half3(0.93, 0.88, 0.79), 0.42h) * half(1.0 + laid + 0.09 * pulp);
}

/// The type on a page, `u` from the spine and `v` from its middle: a page of
/// a book (`BookPrint`, in the board's picture), its lines turned about by
/// `other`. On the page the camera draws up from (0) the stage's own fades
/// into it, getting smaller with it.
static half3 wlPageInk(SwiftUI::Layer layer, texture2d<half> board, thread const WLBook &book, float u, float v, float side, float other, float lean = 1.0) {
    constexpr sampler edge(address::clamp_to_edge, filter::linear);
    const half3 paper = half3(0.957, 0.932, 0.874);
    const float pitch = 14.0, rows = 33.0, head = 42.0, inner = 46.0, outer = 38.0;
    if (other > 28.5) { return wlFlyleaf(board.sample(edge, float2(560.0, 900.0) / float2(board.get_width(), board.get_height())).rgb, float2(u, v)); }
    // How far down and across the page of print, at the size it has now.
    float grown = book.type / 3.5, x = u * grown, y = v * grown + wlPage.y * 0.5;
    half3 colour = paper;
    float line = (y - head) / pitch;
    float right = other > 0.0 ? wlPage.x : max(wlPage.x, book.wide * grown);
    if (line > 0.0 && line < rows && x > inner - 2.0 && x < right - outer + 2.0) {
        float turned = floor(rows * fract(other * 0.381 + (side > 0.0 ? 0.0 : 0.5)));
        float2 at = float2(side > 0.0 ? x : x - inner + outer, head + fract((line + turned) / rows) * rows * pitch);
        // A left hand page has its wide margin at the other side.
        if (side < 0.0) { at.x = wlPage.x - outer - (x - inner); }
        float2 dots = float2(824.0, 0.0) + clamp(at, 0.5, wlPage - 0.5) * 3.0;
        // Seen slantwise the letters are narrow: a few taps across keep them whole.
        float2 one = 1.0 / float2(board.get_width(), board.get_height());
        half ink = 0.0h;
        for (int i = 0; i < 4; i++) { ink += board.sample(edge, (dots + float2((float(i) - 1.5) * 0.75 * lean, (i & 1) ? 0.6 : -0.6)) * one).r * 0.25h; }
        colour = paper * (1.0h - 0.84h * ink);
    }
    if (other > 0.0 || book.close < 0.005) { return colour; }
    float2 far = float2(side * u, v) * book.type * book.zoomed / (book.stage * 0.5);
    float edge_ = max(abs(far.x), abs(far.y)), soft = 0.02 + 0.5 * saturate((book.type - 1.0) * 1.5);
    // It goes from the edges in, the line being sung last.
    float shows = smoothstep(1.0, 1.0 - soft, edge_) * smoothstep(book.close + 0.05, book.close - 0.08, length(far * float2(0.8, 1.0)));
    if (book.type < 1.0005) { shows = 1.0; }
    if (shows < 0.002 || edge_ >= 1.0) { return colour; }
    half4 ink = layer.sample(book.stage * 0.5 * (1.0 + far));
    return mix(colour, ink.rgb + paper * (1.0h - ink.a), half(shows));
}

/// The cut edges of the pages, `along` the edge and `up` the block: packed
/// leaves, sewn in gatherings, no two quite level.
static half3 wlPageEdge(float along, float up, float high) {
    const half3 paper = half3(0.97, 0.90, 0.77);
    float wander = sin(along * 0.021) * 0.5 + sin(along * 0.0073 + 2.0) * 0.8;
    float leaf = (up + wander * smoothstep(0.0, 8.0, up) * smoothstep(0.0, 8.0, high - up) * 0.6) / 1.9;
    float row = floor(leaf), in = fract(leaf);
    float tone = 0.82 + 0.18 * wlHash1(row) + 0.05 * sin(along * 0.05 + row * 2.4);
    tone *= 1.0 - 0.40 * smoothstep(0.62, 1.0, in) * (0.45 + 0.55 * wlHash1(row + 9.0));
    float gathering = fract(up / 11.4);
    tone *= 1.0 - 0.34 * smoothstep(0.86, 0.95, gathering) * smoothstep(1.0, 0.97, gathering);
    // Dark where they go in under the boards.
    tone *= 0.50 + 0.50 * smoothstep(0.0, 7.0, up) * smoothstep(0.0, 9.0, high - up);
    return paper * half(tone);
}

/// A page bends down into the spine: how far along it `u` lies, seen from
/// above, and the soft shade there.
static float wlBent(float u, float crease) { return u + 13.0 * crease * (1.0 - exp(-u / 24.0)); }
static half3 wlCreased(half3 colour, float u, float crease) {
    return colour * half(1.0 - crease * (0.24 * exp(-u / 7.0) + 0.17 * exp(-u / 44.0)));
}

/// How far from a box standing on the desk the way to a light passes, and at
/// what height: `way` along the desk for each point up.
static float2 wlPasses(float2 p, float2 way, float high, float2 lo, float2 hi) {
    // Along a line the distance only falls and then rises.
    float a = 0.0, b = high;
    for (int i = 0; i < 7; i++) {
        float m = mix(a, b, 0.45), n = mix(a, b, 0.55);
        if (wlBoxEdge(p + way * m, lo, hi, 2.0) < wlBoxEdge(p + way * n, lo, hi, 2.0)) { b = n; } else { a = m; }
    }
    float h = (a + b) * 0.5;
    return float2(wlBoxEdge(p + way * h, lo, hi, 2.0), h);
}

/// How much of one light the book keeps from a point of the desk: `soft` is
/// how fast its shadow's edge spreads with the height it falls from.
static float wlBookShade(thread const WLBook &book, float2 p, float2 way, float soft) {
    float open = saturate((book.cover - 2.75) / 0.36);
    float2 by = wlPasses(p, way, wlThick * 2.0 + book.right, float2(-3.0, -wlBoard.y * 0.5), float2(max(wlBoard.x, book.wide), wlBoard.y * 0.5));
    float w = 2.5 + by.y * soft, shade = smoothstep(w, -w, by.x);
    if (open > 0.01) {
        by = wlPasses(p, way, wlThick + (book.left + (book.hinge.y - wlThick) * 0.4) * open, float2(-max(wlBoard.x, book.wide) * open, -wlBoard.y * 0.5), float2(0.0, wlBoard.y * 0.5));
        w = 2.5 + by.y * soft;
        shade = max(shade, smoothstep(w, -w, by.x) * smoothstep(0.0, 0.2, open));
    }
    if (book.cover > 0.05 && book.hinge.y > wlThick + 1.0) {
        // The board on its way over.
        float past = 1e4, high = 0.0;
        for (int i = 0; i < 9; i++) {
            float along = wlBoard.x * (float(i) + 0.5) / 9.0, h = book.hinge.y + sin(book.cover) * along, x = book.hinge.x + cos(book.cover) * along;
            float reach = 5.0 + abs(cos(book.cover) - way.x * sin(book.cover)) * wlBoard.x / 13.0;
            float d = wlBoxEdge(p + way * h, float2(x - reach, -wlBoard.y * 0.5), float2(x + reach, wlBoard.y * 0.5), 2.0);
            if (d < past) { past = d; high = h; }
        }
        w = 10.0 + high * soft;
        shade = max(shade, smoothstep(w, -w, past));
    }
    return shade;
}

/// The shadow the book throws on the desk.
static float wlDeskShadow(float2 p, thread const WLBook &book, thread const WLDesk &desk) {
    float3 up = float3(0.0, 0.0, 1.0), here = float3(p.x - wlBoard.x * 0.5, p.y, 0.0);
    const float3 eye = float3(0.30, 0.59, 0.11);
    float all = dot(desk.room(), eye) * 1.3, kept = 0.0;
    for (int i = 0; i < 3; i++) {
        float3 l = desk.lamp(i) - here;
        float dd = max(dot(l, l), 900.0), light = dot(desk.lit(i), eye) * max(l.z, 0.0) / (dd * sqrt(dd));
        if (light < 0.002) { continue; }
        all += light;
        float3 at = desk.lamp(i) + float3(wlBoard.x * 0.5, 0.0, 0.0);
        kept += light * wlBookShade(book, p, (at.xy - p) / at.z, at.z > 300.0 ? 0.13 : 0.30);
    }
    float day = dot(desk.day(), eye) * dot(up, desk.window()) * (0.15 + 0.85 * wlWindowLight(desk, here));
    all += day;
    kept += day * wlBookShade(book, p, desk.window().xy / desk.window().z, 0.06);
    // Close to it, the room's light is kept off too.
    float touch = max(wlBoxEdge(p, float2(-wlBoard.x * saturate((book.cover - 2.75) / 0.36), -wlBoard.y * 0.5), wlBoard * float2(1.0, 0.5), 3.0), 0.0);
    kept += dot(desk.room(), eye) * 1.3 * (0.62 * exp(-touch / 34.0) + 0.24 * exp(-touch / 6.0));
    // As dark as the picture's film would have it.
    return 1.0 - pow(saturate(1.0 - kept / max(all, 1e-4)), 0.62);
}

static half4 wlBookRay(float2 q, thread const WLBook &book, thread const WLDesk &desk, float3 pivot, float3 eye,
                       SwiftUI::Layer layer, texture2d<half> board) {
    constexpr sampler edge(address::clamp_to_edge, filter::linear);
    // From the eye through this point of the glass, in the book's space.
    float3 o = eye + pivot, d = float3(q.x - eye.x, q.y - eye.y, -eye.z), face = 0;
    float half_ = wlPage.y * 0.5, reach = max(wlBoard.x, book.wide) + 8.0;
    if (wlBoxHit(o, d, float3(book.cover > 0.4 ? -reach : -12.0, -wlBoard.y * 0.5 - 2.0, -1.0), float3(reach, wlBoard.y * 0.5 + 2.0, book.highest), face) < 0.0) { return half4(0); }

    // What it is made of there, which way that faces, and how it is shaded.
    float best = 1e9, shade = 1.0;
    half3 colour = 0;
    float3 n = float3(0, 0, 1);
    bool front = false;
    half4 stamped = 0;
    // The board is in the picture's corner, at two dots to the point.
    float2 dots = 1.0 / float2(board.get_width(), board.get_height());
    half4 plain = board.sample(edge, float2(560.0, 900.0) * dots);
    half3 cloth = plain.rgb / max(plain.a, 0.01h);

    // The back board.
    float t = wlBoxHit(o, d, float3(0.0, -wlBoard.y * 0.5, 0.0), float3(wlBoard.x, wlBoard.y * 0.5, wlThick), face);
    if (t > 0.0 && t < best) { best = t; n = face; colour = wlWoven(cloth, (o + d * t).xy); }

    // The pages lying on it, and those still to come over.
    if (book.right > 0.3) {
        t = wlBoxHit(o, d, float3(0.0, -half_, wlThick), float3(book.wide, half_, wlThick + book.right), face);
        if (t > 0.0 && t < best) {
            best = t; n = face;
            float3 p = o + d * t;
            if (face.z > 0.5) {
                colour = wlCreased(wlPageInk(layer, board, book, wlBent(p.x, book.crease), p.y, 1.0, book.landed > 0.5 ? 20.0 + book.landed : 0.0), p.x, book.crease);
                // Under the board coming down, and under the leaves.
                float over = smoothstep(1.9, 0.1, book.cover);
                shade = (1.0 - 0.72 * over * (0.45 + 0.55 * smoothstep(wlBoard.x, 0.0, p.x))) * book.shade;
                // It curves down into the spine.
                n = normalize(float3(-0.55 * book.crease * exp(-p.x / 26.0), 0.0, 1.0));
            } else { colour = wlPageEdge(abs(face.x) > 0.5 ? p.y : p.x, p.z - wlThick, book.right); }
        }
    }
    // The front board, about its hinge.
    {
        float2 a = float2(cos(book.cover), sin(book.cover)), m = float2(-a.y, a.x), from = o.xz - book.hinge;
        float3 lo = float3(dot(from, a), o.y, dot(from, m)), ld = float3(dot(d.xz, a), d.y, dot(d.xz, m));
        // The pages still lying on it.
        t = book.left > 0.3 ? wlBoxHit(lo, ld, float3(0.0, -half_, -book.left), float3(book.wide, half_, 0.0), face) : -1.0;
        if (t > 0.0 && t < best) {
            best = t;
            float3 p = lo + ld * t;
            n = float3(a.x * face.x + m.x * face.z, face.y, a.y * face.x + m.y * face.z);
            if (face.z < -0.5) {
                colour = wlCreased(wlPageInk(layer, board, book, wlBent(p.x, book.crease), p.y, -1.0, book.gone > 0.5 ? 3.0 + book.gone : 0.0), p.x, book.crease);
                n = normalize(n - float3(a.x, 0.0, a.y) * 0.55 * book.crease * exp(-p.x / 26.0));
            } else { colour = wlPageEdge(abs(face.x) > 0.5 ? p.y : p.x, -p.z, book.left); }
        }
        t = wlBoxHit(lo, ld, float3(0.0, -wlBoard.y * 0.5, 0.0), float3(wlBoard.x, wlBoard.y * 0.5, wlThick), face);
        if (t > 0.0 && t < best) {
            best = t;
            float3 p = lo + ld * t;
            n = float3(a.x * face.x + m.x * face.z, face.y, a.y * face.x + m.y * face.z);
            if (face.z > 0.5) {
                front = true;
                float2 round = wlBoardRound(p.xy);
                stamped = board.sample(edge, clamp(float2(p.x, p.y + wlBoard.y * 0.5) * 2.0, 0.5, float2(wlBoard * 2.0 - 0.5)) * dots);
                n = normalize(n + float3(a.x * round.x, round.y, a.y * round.x));
            } else if (face.z < -0.5) {
                // Its endpaper: plain, the cloth's colour in paler paper.
                float in = min(min(wlBoard.x - p.x, wlBoard.y * 0.5 - abs(p.y)), p.x + 40.0) - 11.0;
                colour = wlFlyleaf(cloth, p.xy) * half(0.72 + 0.28 * smoothstep(0.0, 60.0, p.x));
                // The cloth is turned in over its edges, under the paper.
                colour = mix(colour * half(1.0 + 0.10 * exp(-abs(in) / 0.7)), wlWoven(cloth, p.xy) * half(1.0 - 0.35 * exp(min(in, 0.0) / 1.6)), half(smoothstep(0.35, -0.35, in)));
            } else {
                // Its edges, cloth over board, rounded.
                float up = p.z / wlThick * 2.0 - 1.0;
                n = normalize(n + 0.7 * up * float3(m.x, 0.0, m.y));
                colour = wlWoven(cloth, float2(abs(face.x) > 0.5 ? p.y : p.x, p.z));
            }
        }
    }

    // The spine, standing beside the pages from the back board to that hinge.
    if (book.hinge.y > wlThick + 0.5) {
        t = wlBoxHit(o, d, float3(0.0, -wlBoard.y * 0.5, 0.0), float3(4.5, wlBoard.y * 0.5, book.hinge.y - 0.5), face);
        if (t > 0.0 && t < best) { best = t; n = face; front = false; shade = 0.92; float3 p = o + d * t; colour = wlWoven(cloth, float2(p.z, p.y + p.x)); }
    }

    // The leaves in the air.
    int leaf = -1, bit = 0;
    float across = 0.0, down = 0.0;
    float fits = book.wide / float(wlBits);
    device const float *curve = book.leaves + 1;
    for (int i = 0; i < book.airborne; i++, curve += 2 * wlBits + 3) {
        float2 next = float2(curve[0], curve[1]);
        for (int j = 0; j < wlBits; j++) {
            float2 at = next;
            next = float2(curve[2 * j + 2], curve[2 * j + 3]);
            float2 e = next - at, w = at - o.xz;
            float cross_ = d.x * e.y - d.z * e.x, along = (w.x * d.z - w.y * d.x) / cross_;
            if (!(along >= 0.0 && along <= 1.0)) { continue; }
            float tl = (w.x * e.y - w.y * e.x) / cross_, v = o.y + d.y * tl;
            if (tl > 0.0 && tl < best && abs(v) < half_) {
                best = tl; leaf = i; bit = j; across = (float(j) + along) * fits; down = v;
            }
        }
    }
    if (best > 1e8) { return half4(0); }
    float3 p = o + d * best - float3(wlBoard.x * 0.5, 0.0, 0.0);
    if (leaf >= 0) {
        device const float *of = book.leaves + leaf * (2 * wlBits + 3);
        float i = of[0];
        // Which way it faces, eased from each flat bit to the next.
        float2 e = float2(of[2 * bit + 3] - of[2 * bit + 1], of[2 * bit + 4] - of[2 * bit + 2]);
        float inside = across / fits - float(bit) - 0.5;
        int by = clamp(bit + (inside > 0.0 ? 1 : -1), 0, wlBits - 1);
        float2 f = float2(of[2 * by + 3] - of[2 * by + 1], of[2 * by + 4] - of[2 * by + 2]);
        bool lefts = d.x * e.y - d.z * e.x < 0.0;
        e = mix(e, f, abs(inside));
        float2 m = normalize(float2(e.y, -e.x));
        if (!lefts) { m = -m; }
        float lean = min(5.0, 1.0 / max(0.12, abs(dot(normalize(d), float3(m.x, 0.0, m.y)))));
        colour = lefts ? wlPageInk(layer, board, book, wlBent(across, book.crease), down, -1.0, i < 0.5 ? 0.0 : 3.0 + i, lean) : wlPageInk(layer, board, book, wlBent(across, book.crease), down, 1.0, 21.0 + i, lean);
        colour = wlCreased(colour, across, book.crease);
        // Lit through as well as on it.
        n = float3(m.x, 0.0, m.y);
        float3 light = 0.80 * wlDeskLight(desk, p, n) + 0.34 * wlDeskLight(desk, p, -n);
        return half4(half3(mix(float3(colour), wlFilm(wlLinear(colour) * light * 1.1), book.lit)), 1.0h);
    }
    if (front) { return half4(wlBoardFace(stamped, desk, p, n, -normalize(d)), 1.0h); }
    return half4(half3(mix(float3(colour) * (1.0 - (1.0 - shade) * 0.5), wlFilm(wlLinear(colour) * wlDeskLight(desk, p, n) * shade * 1.1), book.lit)), 1.0h);
}

/// The page on the stage closing into its book, as `pose` has it. Shut, its
/// front board (`board`) is exactly a card of `wlBoard` in the middle of the
/// stage. Where the book is not, only the shadow it throws on the desk.
[[ stitchable ]] half4 wlBookClose(float2 position, SwiftUI::Layer layer, float2 size, texture2d<half> board, device const float *floats, int count) {
    if (count < wlDeskFloats + 26) { return layer.sample(position); }
    WLDesk desk = { floats };
    device const float *pose = floats + wlDeskFloats;
    WLBook book;
    book.stage = size;
    book.zoomed = pose[0]; book.wide = pose[1]; book.crease = pose[2];
    book.left = pose[3]; book.right = pose[4]; book.cover = pose[5]; book.hinge = float2(pose[6], pose[7]);
    book.gone = pose[8]; book.landed = pose[9]; book.shade = pose[10]; book.highest = pose[11]; book.lit = pose[12];
    float zoom = pose[13];
    float3 pivot = float3(pose[14], pose[15], pose[16]), eye = float3(pose[17], pose[18], pose[19]);
    int rays = int(pose[20]);
    book.type = pose[21]; book.close = pose[22];
    book.airborne = int(pose[23]);
    book.leaves = pose + 24;

    float2 q = (position - size * 0.5) / zoom;
    // Two or four rays to a point: smooth edges, whatever is in front of what.
    const float2 spread[4] = { float2(-0.19, -0.06), float2(0.19, 0.06), float2(0.06, -0.19), float2(-0.06, 0.19) };
    half4 sum = 0;
    for (int i = 0; i < rays; i++) { sum += wlBookRay(rays == 1 ? q : q + spread[i] / zoom, book, desk, pivot, eye, layer, board); }
    sum /= half(rays);
    if (sum.a > 0.995h) { return sum; }
    float2 glass = eye.xy + pivot.xy, table = glass + (q - eye.xy) * (eye.z + pivot.z) / eye.z;
    return sum + (1.0h - sum.a) * half4(0, 0, 0, half(wlDeskShadow(table, book, desk) * book.lit));
}
