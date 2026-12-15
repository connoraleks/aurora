#include <metal_stdlib>
using namespace metal;

// Draws a page turn: the page underneath (with the turning page's shadow on it), the facing
// page of a spread that stays put, and the turning sheet itself, bent around a cylinder.
// The lighting is ours, so dark pages get a dark turn: no white sheen.
//
// The sheet has its own space (see CurlGeometry.swift): spine at x = 0, free edge at
// x = sheetSize.x, y down, z towards the reader. On screen, x = spineX + direction * x, so
// a backward turn on a spread (the left page going over to the right) is the same turn
// mirrored.

// Matches `CurlUniforms` in PageCurlView.swift, field for field.
struct CurlUniforms {
    float4 background;   // the theme's page colour
    float4 sheen;        // rgb: highlight colour; a: its strength
    float2 viewSize;     // points
    float2 sheetSize;    // points
    float2 axisPoint;    // sheet space
    float2 normal;       // sheet space, unit, towards the free edge
    float radius;
    float spineX;        // screen x of the spine, points
    float direction;     // +1, or -1 when mirrored
    float seeThrough;    // > 0: the back is blank paper showing the front through it this much
    float shade;         // how much the bend darkens as it turns from the light
    float backLift;      // paper tone added to the back of the sheet while it turns
    float shadow;        // the shadow the turning page casts on the page beneath
    float shadowWidth;   // points
};

// Matches `QuadParams` in PageCurlView.swift.
struct QuadParams {
    float4 rect;         // screen points: x, y, width, height
    float4 options;      // x = 1: the turning page's shadow falls on this page
};

struct SheetOut {
    float4 position [[position]];
    float2 uv;
    float3 normal;       // screen space (y down, z towards the reader)
    float facing;        // > 0 front, < 0 back
};

struct QuadOut {
    float4 position [[position]];
    float2 uv;
    float2 sheet;        // the point in sheet space, for the shadow
    float shadowed;
};

// The shadow of the turned-over part of the sheet on a flat point beneath it: on the sheet's
// own flat part, and on a spread's facing page once the sheet is past the spine. `p` is the
// point in sheet space and `s` how far it is past the axis (it lies flat: s <= 0).
//
// The turned-over part is the sheet folded back over the bend, so the point of the sheet
// that would lie right above `p` is `p` pushed out by the same fold. If that point is on the
// sheet, `p` is covered; if not, how far it is off the sheet is how far `p` is from the
// turned-over part's edge, and the shadow falls off with that.
static float flapShadow(float2 p, float s, constant CurlUniforms &u) {
    float r = max(u.radius, 0.001);
    float2 n = u.normal;
    float2 above = p + n * (M_PI_F * r - 2.0 * s);
    float2 off = max(float2(0.0), max(-above, above - u.sheetSize));
    // How much of the sheet has turned over, at its widest: a sliver casts a sliver of
    // shadow, close in, and it widens and deepens as more of the page comes over.
    float2 a = u.axisPoint;
    float2 size = u.sheetSize;
    float farthest = max(max(dot(-a, n), dot(float2(size.x, 0.0) - a, n)),
                         max(dot(float2(0.0, size.y) - a, n), dot(size - a, n)));
    float turned = max(farthest - M_PI_F * r, 0.0);
    float reach = min(u.shadowWidth * 0.7, 2.0 + 0.4 * turned);
    float strength = 0.8 * u.shadow * exp(-length(off) / reach) * smoothstep(0.0, 40.0, turned);
    // Fades in as the page lifts, so a page at rest casts none.
    return strength * clamp(u.radius / 12.0, 0.0, 1.0);
}

static float4 toClip(float2 screen, float depth, float2 viewSize) {
    return float4(screen.x / viewSize.x * 2.0 - 1.0, 1.0 - screen.y / viewSize.y * 2.0, depth, 1.0);
}

vertex SheetOut sheetVertex(uint vid [[vertex_id]],
                            const device float2 *grid [[buffer(0)]],
                            constant CurlUniforms &u [[buffer(1)]]) {
    float2 uv = grid[vid];
    float2 p = uv * u.sheetSize;
    float2 n = u.normal;
    float r = max(u.radius, 0.001);
    float s = dot(p - u.axisPoint, n);
    float3 position;
    float3 normal;
    float lift = 0.0;
    if (s <= 0.0) {
        position = float3(p, 0.0);
        normal = float3(0.0, 0.0, 1.0);
    } else if (s < M_PI_F * r) {
        float a = s / r;
        float2 base = p - s * n;
        position = float3(base + n * (r * sin(a)), r * (1.0 - cos(a)));
        normal = float3(-n * sin(a), cos(a));
    } else {
        float2 base = p - s * n;
        position = float3(base - n * (s - M_PI_F * r), 2.0 * r);
        normal = float3(0.0, 0.0, -1.0);
        // Keeps the turned-over part in front of the flat part as the bend flattens out.
        lift = 0.5;
    }
    float2 screen = float2(u.spineX + u.direction * position.x, position.y);
    float depth = clamp(0.5 - (position.z + lift) * 0.001, 0.05, 0.5);

    SheetOut out;
    out.position = toClip(screen, depth, u.viewSize);
    out.uv = uv;
    out.normal = float3(normal.x * u.direction, normal.y, normal.z);
    out.facing = normal.z;
    return out;
}

fragment float4 sheetFragment(SheetOut in [[stage_in]],
                              constant CurlUniforms &u [[buffer(0)]],
                              texture2d<float> front [[texture(0)]],
                              texture2d<float> back [[texture(1)]]) {
    constexpr sampler pages(filter::linear, address::clamp_to_edge);
    bool mirrored = u.direction < 0.0;
    // The front's own left-to-right, and the back's: seen from behind, a page is reversed.
    float2 frontUV = float2(mirrored ? 1.0 - in.uv.x : in.uv.x, in.uv.y);
    float2 backUV = float2(mirrored ? in.uv.x : 1.0 - in.uv.x, in.uv.y);

    bool isFront = in.facing >= 0.0;
    float3 n = normalize(in.normal);
    if (!isFront) n = -n;

    float4 color;
    if (isFront) {
        color = front.sample(pages, frontUV);
    } else if (u.seeThrough > 0.0) {
        // One page on its own: its back is blank paper with the print showing through.
        float4 print = front.sample(pages, frontUV);
        color = mix(u.background, print, u.seeThrough);
    } else {
        color = back.sample(pages, backUV);
    }
    // A paper tone on the back, so the turning page can be told from a black page beneath
    // it. It comes and goes with the bend, so a page at rest is exactly as drawn.
    if (!isFront) color.rgb += u.backLift * clamp(u.radius / 12.0, 0.0, 1.0);

    // Light from the top left, in front of the page. A flat page is exactly as drawn; the
    // bend darkens as it turns away from the light. Multiplying keeps a black page black.
    float3 light = normalize(float3(-0.35, -0.45, 1.0));
    float lit = clamp(max(dot(n, light), 0.0) / light.z, 0.0, 1.0);
    float3 rgb = color.rgb * mix(1.0, lit, u.shade);

    // The part still lying flat, under the edge of the part that has turned over.
    float2 p = in.uv * u.sheetSize;
    float s = dot(p - u.axisPoint, u.normal);
    if (isFront && s <= 0.0) rgb *= 1.0 - flapShadow(p, s, u);

    // A soft sheen along the bend, strongest where the page leans 45° towards the light,
    // none where it lies flat.
    float tilt = clamp(1.0 - n.z, 0.0, 1.0);
    float highlight = max(dot(n, light), 0.0) * sin(M_PI_F * tilt);
    rgb += u.sheen.rgb * u.sheen.a * highlight;

    return float4(clamp(rgb, 0.0, 1.0), 1.0);
}

vertex QuadOut quadVertex(uint vid [[vertex_id]],
                          constant QuadParams &q [[buffer(0)]],
                          constant CurlUniforms &u [[buffer(1)]]) {
    float2 corner = float2(vid & 1, vid >> 1);
    float2 screen = q.rect.xy + corner * q.rect.zw;
    QuadOut out;
    out.position = toClip(screen, 0.9, u.viewSize);
    out.uv = corner;
    out.sheet = float2((screen.x - u.spineX) * u.direction, screen.y);
    out.shadowed = q.options.x;
    return out;
}

fragment float4 quadFragment(QuadOut in [[stage_in]],
                             constant CurlUniforms &u [[buffer(0)]],
                             texture2d<float> page [[texture(0)]]) {
    constexpr sampler pages(filter::linear, address::clamp_to_edge);
    float4 color = page.sample(pages, in.uv);
    if (in.shadowed > 0.5) {
        float past = dot(in.sheet - u.axisPoint, u.normal);
        float s = past - u.radius;
        if (s > 0.0) {
            // The turning page's shadow, falling off from the bend.
            float strength = u.shadow * exp(-s / max(u.shadowWidth, 1.0));
            // Fades in as the page lifts, so a page at rest casts none.
            strength *= clamp(u.radius / 12.0, 0.0, 1.0);
            color.rgb *= 1.0 - strength;
        } else if (past <= 0.0) {
            // A spread's facing page, under the page coming over onto it.
            color.rgb *= 1.0 - flapShadow(in.sheet, past, u);
        }
    }
    return float4(color.rgb, 1.0);
}
