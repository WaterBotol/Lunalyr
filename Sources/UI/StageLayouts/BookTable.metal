#include <metal_stdlib>
using namespace metal;

// Book's own player: a frame of the film of a book closing (BookFilm.swift)
// on the album's desk, bound in its cloth, its cover on the front.

struct WLTable {
    // From the stage's points to the front cover, and to the desk.
    float3x3 cover, desk;
    // The stage's points across and down the drawable, and of its corner from the stage's middle.
    float2 size, corner;
    // The front board's angle from shut; and 1 with the still of the shut book laid over the film, 2 without a film, 3 the desk alone.
    // How far out of focus the film is (points), as it takes over from the page.
    float angle, still, soft;
};

struct WLTableOut { float4 position [[position]]; float2 at; };

vertex WLTableOut wlTableVertex(uint n [[vertex_id]]) {
    float2 at = float2((n << 1) & 2, n & 2);
    return { float4(at * float2(2, -2) + float2(-1, 1), 0, 1), at };
}

static float3 wlTableLinear(float3 c) { return select(pow((c + 0.055) / 1.055, 2.4), c / 12.92, c <= 0.04045); }

// The film is ten bits, video range, Rec. 709.
static float3 wlTableFilm(texture2d<float> luma, texture2d<float> chroma, float2 uv) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float y = (luma.sample(s, uv).r * 1023.984 - 64.0) / 876.0;
    float2 c = (chroma.sample(s, uv).rg * 1023.984 - 512.0) / 896.0;
    return saturate(float3(y + 1.5748 * c.y, y - 0.1873 * c.x - 0.4681 * c.y, y + 1.8556 * c.x));
}

fragment float4 wlTableFragment(WLTableOut in [[stage_in]], constant WLTable &t [[buffer(0)]],
                                texture2d<float> luma [[texture(0)]], texture2d<float> chroma [[texture(1)]],
                                texture2d<float> shut [[texture(2)]], texture2d<float> wood [[texture(3)]], texture2d<float> board [[texture(4)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
    constexpr sampler tiled(filter::linear, mip_filter::linear, address::mirrored_repeat);
    float2 p = t.corner + in.at * t.size;
    // The desk: twenty units by sixteen of its thirty-four by twenty-four.
    float3 d = t.desk * float3(p, 1);
    float2 on = float2(7.0 / 34.0, 4.0 / 24.0) + d.xy / d.z * float2(20.0 / 34.0, 16.0 / 24.0);
    float3 colour = wlTableLinear(wood.sample(tiled, on).rgb);

    float3 book = 0;
    float over = 0, cloth = 0;
    float2 uv = p / float2(2600, 1500) + 0.5;
    if (t.still < 1.5 && all(uv > 0.0) && all(uv < 1.0)) {
        if (t.soft > 0.05) {
            // Points evenly over the lens.
            for (int i = 0; i < 20; i++) {
                float r = sqrt((float(i) + 0.5) / 20.0) * t.soft, a = float(i) * 2.39996;
                float2 at = saturate(uv + r * float2(cos(a), sin(a)) / float2(2600, 1500));
                book += wlTableLinear(wlTableFilm(luma, chroma, float2(at.x, min(at.y, 0.9992) * 2.0 / 3.0))) / 20.0;
            }
        } else {
            book = wlTableLinear(wlTableFilm(luma, chroma, float2(uv.x, min(uv.y, 0.9992) * 2.0 / 3.0)));
        }
        float2 half_ = float2(clamp(uv.x, 0.0006, 0.9994) * 0.5, 2.0 / 3.0 + clamp(uv.y, 0.001, 0.999) / 3.0);
        over = wlTableFilm(luma, chroma, half_).g;
        cloth = wlTableFilm(luma, chroma, half_ + float2(0.5, 0)).g;
    }
    // The shut book close: 760 points by 840, its three pictures side by side.
    uv = p / float2(760, 840) + 0.5;
    if (t.still > 0.5 && t.still < 2.5 && all(uv > 0.0) && all(uv < 1.0)) {
        float2 in3 = float2(clamp(uv.x, 0.001, 0.999) / 3.0, uv.y), edge = min(uv, 1.0 - uv);
        float w = smoothstep(0.0, 0.07, min(edge.x, edge.y));
        book = mix(book, wlTableLinear(shut.sample(smooth, in3).rgb), w);
        over = mix(over, wlTableLinear(shut.sample(smooth, in3 + float2(1.0 / 3.0, 0)).rgb).g, w);
        cloth = mix(cloth, wlTableLinear(shut.sample(smooth, in3 + float2(2.0 / 3.0, 0)).rgb).g, w);
    }
    colour *= 1.0 - over;

    // Filmed in a middling grey: the light on it is the picture over that grey.
    float4 plain = board.sample(smooth, float2(560.0 / 824.0, 900.0 / 1120.0), level(3));
    float3 bound = wlTableLinear(plain.rgb / max(plain.a, 0.01));
    // (The cloth a little under the light on it, for the player's small type:
    // seven to one at its brightest.)
    float dim = 0.76;
    float3 dressed = book * mix(float3(1), bound / 0.5 * dim, cloth);
    float3 c = t.cover * float3(p, 1);
    float2 face = c.xy / c.z;
    if (t.angle < 1.5 && abs(c.z) > 1e-6 && all(face > 0.0) && all(face < 1.0)) {
        float4 painted = board.sample(smooth, face);
        float3 cover = wlTableLinear(painted.rgb / max(painted.a, 0.01));
        float foil = saturate((1.0 - painted.a) * 2.0);
        // Foil answers the window as the board comes down past it.
        float glint = face.x * 0.8 + face.y * 0.5 - 0.35 - t.angle * 1.5;
        float2 place = face * float2(412, 560);
        if (!(all(place > float2(82, 50)) && all(place < float2(342, 310)))) { cover *= dim; }
        cover *= 1.0 + foil * (0.9 * exp(-glint * glint * 9.0) - 0.05);
        // (Its rounded edges keep the cloth.)
        float2 edge = min(face * float2(412, 560), (1.0 - face) * float2(412, 560));
        dressed = mix(dressed, book / 0.5 * cover, cloth * smoothstep(0.5, 2.5, min(edge.x, edge.y)));
    }
    return float4(colour + dressed, 1);
}
