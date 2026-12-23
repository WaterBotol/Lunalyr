#include <metal_stdlib>
using namespace metal;

// Book's own player: a frame of the film of a book closing (BookFilm.swift)
// on its desk, bound in the album's cloth, the album's cover on the front.

struct WLTable {
    // From the stage's points to the front cover.
    float3x3 cover;
    // The stage's points across and down the drawable, and of its corner from the stage's middle.
    float2 size, corner;
    // The front board's angle from shut; and 1 with the desk's still in place of its film.
    // How far out of focus the film is (points), as it takes over from the page.
    float angle, still, soft;
    // The page's light over the desk's, as one takes over from the other, and how much of it there still is.
    float4 light;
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
                                texture2d<float> shut [[texture(2)]], texture2d<float> board [[texture(3)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 p = t.corner + in.at * t.size;
    // The picture is two thirds of a frame, and under it where it is cloth.
    float2 whole = p / float2(2600, 1500) + 0.5, uv = clamp(whole, 0.0006, 0.9994), below = float2(uv.x * 0.5, (2.0 + uv.y) / 3.0);
    float3 book = 0;
    float cloth = 0;
    if (t.still > 0.5) {
        book = wlTableLinear(shut.sample(smooth, float2(uv.x, uv.y * 2.0 / 3.0)).rgb);
        cloth = shut.sample(smooth, below).g;
    } else {
        if (t.soft > 0.05) {
            // Points evenly over the lens.
            for (int i = 0; i < 20; i++) {
                float r = sqrt((float(i) + 0.5) / 20.0) * t.soft, a = float(i) * 2.39996;
                float2 at = clamp(uv + r * float2(cos(a), sin(a)) / float2(2600, 1500), 0.0006, 0.9994);
                book += wlTableLinear(wlTableFilm(luma, chroma, float2(at.x, at.y * 2.0 / 3.0))) / 20.0;
            }
        } else {
            book = wlTableLinear(wlTableFilm(luma, chroma, float2(uv.x, uv.y * 2.0 / 3.0)));
        }
        cloth = wlTableFilm(luma, chroma, below).g;
    }

    // Filmed in a middling grey: the light on it is the picture over that grey.
    float4 plain = board.sample(smooth, float2(560.0 / 824.0, 900.0 / 1120.0), level(3));
    float3 bound = wlTableLinear(plain.rgb / max(plain.a, 0.01));
    // (The cloth a little under the light on it, for the player's small type:
    // seven to one at its brightest.)
    float dim = 0.63;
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
    // (Brightened, its lightest parts keep their drawing.)
    float3 lit = dressed * t.light.rgb;
    dressed = mix(lit, select(lit, 0.7 + 0.3 * (1.0 - exp((0.7 - lit) / 0.3)), lit > 0.7), t.light.a);
    // A stage larger than the picture: the light falls away beyond it.
    float2 past = max(abs(p) - float2(1300, 750), 0.0);
    return float4(dressed * exp(-max(past.x, past.y) / 240.0), 1);
}
