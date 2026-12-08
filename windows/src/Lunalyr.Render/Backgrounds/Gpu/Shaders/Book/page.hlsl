// The Book layout's page as the camera sees it (BookLayer.cs), in one pass over the frame:
//
//  * The paper (the Mac's wlBookPaper in Shaders.metal, Lunalyr's own lines, ported as they are): warm, with the cloudy
//    formation of the pulp and a scan of real paper's tooth, fibres and specks, in the page's own coordinates (through the
//    camera's frame, undone here) so it travels with the type, and out of the lens.
//  * The sheet through the lens (the Mac's wlBookLens, ported as it is): the depth of field, each pixel gathering a disc
//    that grows with its distance from the line in focus, and the smear of the camera's travel while the shutter is open.
//  * The light in the room (the Mac's BookLight): brighter where the lamp is, falling off to the frame's edges.
//
// Windows departures: the sheet (type, highlighters, pencil) is drawn over white in colours divided by the paper's, and
// multiplies the paper here, which lands each colour where the Mac's sheet laid over the paper puts it; positions are in
// pixels, so the lens's thresholds are taken in points through PixelScale.

cbuffer Page : register(b0)
{
    float4 InverseX;    // the frame's inverse: stage x from pixel (x, y, 1)
    float4 InverseY;    // and stage y
    float2 Origin;      // where the page's origin is on the stage, in pixels
    float Em;           // pixels an em, at the layout's size
    float Tile;         // one tile of the scan, in ems
    float Grain;        // how strongly the scan's grain shows (0: no scan)
    float FocusY;       // the line in focus on screen, in pixels
    float Band;         // around it, perfectly sharp, in pixels
    float Far;          // the blur's growth above it (pixels a pixel)
    float Near;         // and below it
    float Softest;      // the widest blur, in pixels
    float2 Motion;      // the smear of the camera's travel, in pixels
    float2 Stage;       // the frame, in pixels
    float PixelScale;   // pixels a point
    float Drift;        // the light's slow drift
    float2 ScanSize;    // the scan, in texels
    float Sharp;        // 1: the sheet is drawn as it is (no lens)
    float Padding;
};

Texture2D<float4> Sheet : register(t0);
Texture2D<float4> Scan : register(t1);
SamplerState Clamped : register(s0);
SamplerState Mirrored : register(s1);

static const float3 Paper = float3(0.957, 0.932, 0.874);

// ---------------------------------------------------------------------------------------------------------------
// Ported from Lunalyr's own Metal lines (wlBookHash, wlBookNoise, wlBookFbm, wlBookPaper).
float BookHash(float2 p)
{
    p = frac(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return frac(p.x * p.y);
}

float BookNoise(float2 p)
{
    float2 i = floor(p), f = frac(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    return lerp(lerp(BookHash(i), BookHash(i + float2(1, 0)), u.x),
                lerp(BookHash(i + float2(0, 1)), BookHash(i + float2(1, 1)), u.x), u.y);
}

float BookFbm(float2 p)
{
    float sum = 0.0, amplitude = 0.5;
    [unroll] for (int i = 0; i < 4; i++)
    {
        sum += amplitude * BookNoise(p);
        p = p * 2.03 + 17.1;
        amplitude *= 0.5;
    }
    return sum;
}

float3 PaperAt(float2 position)
{
    float2 stage = float2(dot(InverseX.xyz, float3(position, 1.0)), dot(InverseY.xyz, float3(position, 1.0)));
    float2 p = (stage - Origin) / max(Em, 1.0);
    // Formation: soft clouds at two sizes, broader than one scan.
    float clouds = (BookFbm(p * 0.22) - 0.5) + (BookFbm(p * 1.1 + 9.0) - 0.5) * 0.6;
    // The tooth, fibres and specks of a real sheet, mirrored tile to tile so no seam shows.
    float grain = 0.0;
    if (Grain > 0.0)
    {
        float2 uv = p / float2(Tile, Tile * ScanSize.y / max(ScanSize.x, 1.0));
        grain = Scan.SampleLevel(Mirrored, uv, 0).r - 0.5;
    }
    float shade = 1.0 + clouds * 0.055 + grain * Grain;
    return Paper * shade;
}

// Ported from Lunalyr's own Metal lines (wlBookLens): 48 taps on a golden-angle spiral, turned per pixel by interleaved
// gradient noise, and along the travel at even steps, the same for every pixel.
float3 SheetAt(float2 position)
{
    float2 size = Stage;
    float distance = position.y - FocusY;
    float beyond = max(0.0, abs(distance) - Band);
    float radius = min(Softest, beyond * (distance < 0.0 ? Far : Near));
    float3 sharp = Sheet.SampleLevel(Clamped, position / size, 0).rgb;
    if (Sharp > 0.5 || (radius < 0.35 * PixelScale && length(Motion) < 0.75 * PixelScale)) return sharp;
    float ign = frac(52.9829189 * frac(dot(floor(position), float2(0.06711056, 0.00583715))));
    float turn = ign * 6.2831853;
    float3 sum = 0.0;
    float weights = 0.0;
    [loop] for (int i = 0; i < 48; i++)
    {
        float k = ((float)i + 0.5) / 48.0;
        float angle = (float)i * 2.39996323 + turn;
        float along = frac((float)i * 0.6180340) - 0.5;
        float w = exp(-1.6 * k);
        float2 at = position + sqrt(k) * radius * float2(cos(angle), sin(angle)) + along * Motion;
        sum += Sheet.SampleLevel(Clamped, at / size, 0).rgb * w;
        weights += w;
    }
    return sum / weights;
}

// ---------------------------------------------------------------------------------------------------------------
// The light in the room (the Mac's BookLight): a multiplied radial falloff, and a warm lamp in soft light.
float3 Falloff(float2 position)
{
    float reach = max(Stage.x, Stage.y);
    float t = saturate(length(position - Stage * float2(0.36 + Drift, 0.3)) / (reach * 0.95));
    float3 middle = float3(0.93, 0.92, 0.9), edge = float3(0.74, 0.72, 0.7);
    return t < 0.5 ? lerp(float3(1, 1, 1), middle, t * 2.0) : lerp(middle, edge, t * 2.0 - 1.0);
}

float SoftLight(float b, float s)
{
    if (s <= 0.5) return b - (1.0 - 2.0 * s) * b * (1.0 - b);
    float d = b <= 0.25 ? ((16.0 * b - 12.0) * b + 4.0) * b : sqrt(b);
    return b + (2.0 * s - 1.0) * (d - b);
}

float3 Lamp(float3 colour, float2 position)
{
    float reach = max(Stage.x, Stage.y);
    float t = saturate(length(position - Stage * float2(0.3 + Drift, 0.2)) / (reach * 0.6));
    float alpha = 0.18 * (1.0 - t);
    float3 lamp = float3(1.0, 0.93, 0.82);
    float3 lit = float3(SoftLight(colour.r, lamp.r), SoftLight(colour.g, lamp.g), SoftLight(colour.b, lamp.b));
    return lerp(colour, lit, alpha);
}

float4 main(float4 position : SV_Position) : SV_Target
{
    float2 at = position.xy;
    float3 colour = PaperAt(at) * SheetAt(at);
    colour *= Falloff(at);
    return float4(saturate(Lamp(saturate(colour), at)), 1.0);
}
