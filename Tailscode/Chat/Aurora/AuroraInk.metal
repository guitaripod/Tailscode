#include <metal_stdlib>
using namespace metal;

/// One glyph, or one solid fill, of a text view as the GPU draws it: where its bitmap sits on the
/// canvas in whole pixels, where that bitmap is in the atlas, which character of the text it is,
/// how tall its line is, and the colour the text system would have painted it.
struct AuroraInkGlyph {
    float2 origin;
    float2 size;
    float2 texel;
    float index;
    float line;
    uint colour;
    uint flags;
};

/// Every number a frame is made of, handed over once a frame. The constants are `AuroraField`'s and
/// `StreamCascade`'s, the clock is the display's, and nothing about the look is decided here.
struct AuroraInkUniforms {
    float4 edge;
    float4 spark;
    float4 pen;
    float2 tileOrigin;
    float2 tileSize;
    float2 monoSize;
    float2 colourSize;
    float progress;
    float span;
    float phase;
    float entry;
    float entryFloor;
    float shimmerWidth;
    float shimmerReach;
    float shimmerPeak;
    float landing;
    float rise;
    float softness;
    float trailLength;
    float trailPeak;
    float nibGlow;
    float motion;
    float arrival;
};

constant uint aurora_colour_glyph = 1;
constant uint aurora_solid_fill = 2;

struct AuroraInkVarying {
    float4 position [[position]];
    float2 texel;
    float4 bounds [[flat]];
    float4 colour [[flat]];
    float distance [[flat]];
    float blur [[flat]];
    uint flags [[flat]];
};

struct AuroraPenVarying {
    float4 position [[position]];
    float2 local;
    float kind [[flat]];
};

static float aurora_linear(float channel) {
    return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4);
}

static float aurora_encode(float channel) {
    return channel <= 0.0031308 ? channel * 12.92 : 1.055 * pow(channel, 1.0 / 2.4) - 0.055;
}

/// OKLab, with `Contrast.OKLab`'s coefficients, so the walk from prose colour to accent is the walk
/// the classic renderer makes on the same two colours.
static float3 aurora_to_oklab(float3 rgb) {
    float3 lin = float3(aurora_linear(rgb.r), aurora_linear(rgb.g), aurora_linear(rgb.b));
    float3 lms = float3(
        dot(float3(0.4122214708, 0.5363325363, 0.0514459929), lin),
        dot(float3(0.2119034982, 0.6806995451, 0.1073969566), lin),
        dot(float3(0.0883024619, 0.2817188376, 0.6299787005), lin));
    lms = pow(max(lms, 0.0), 1.0 / 3.0);
    return float3(
        dot(float3(0.2104542553, 0.7936177850, -0.0040720468), lms),
        dot(float3(1.9779984951, -2.4285922050, 0.4505937099), lms),
        dot(float3(0.0259040371, 0.7827717662, -0.8086757660), lms));
}

static float3 aurora_from_oklab(float3 lab) {
    float3 lms = float3(
        lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z,
        lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z,
        lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z);
    lms = lms * lms * lms;
    float3 lin = clamp(
        float3(
            dot(float3(4.0767416621, -3.3077115913, 0.2309699292), lms),
            dot(float3(-1.2684380046, 2.6097574011, -0.3413193965), lms),
            dot(float3(-0.0041960863, -0.7034186147, 1.7076147010), lms)),
        0.0, 1.0);
    return float3(aurora_encode(lin.r), aurora_encode(lin.g), aurora_encode(lin.b));
}

static float3 aurora_blend(float3 one, float3 other, float amount) {
    if (amount <= 0.001) { return one; }
    return aurora_from_oklab(
        mix(aurora_to_oklab(one), aurora_to_oklab(other), clamp(amount, 0.0, 1.0)));
}

/// Ease-out, `StreamCascade.ease`, so the whole product lands on one curve.
static float aurora_ease(float t) {
    float inverse = 1.0 - clamp(t, 0.0, 1.0);
    return 1.0 - inverse * inverse * inverse;
}

/// `StreamCascade.sample`, glyph by glyph: heat toward the accent, the specular band on its own
/// clock, and the entry fade, with the fraction of a character the reveal is part way into faded
/// rather than stepped.
static float3 aurora_wave(float distance, constant AuroraInkUniforms &uniforms) {
    float far = max(distance, 0.0);
    float normalized = min(1.0, far / max(uniforms.span, 1.0));
    float heat = pow(1.0 - normalized, 2.2);
    float centre = uniforms.shimmerReach * uniforms.phase;
    float offset = (far - centre) / uniforms.shimmerWidth;
    float band = exp(-0.5 * offset * offset);
    float fade = 1.0 - min(1.0, far / uniforms.shimmerReach);
    float glow = band * fade * fade * uniforms.shimmerPeak;
    float entered = min(1.0, pow((far + 0.6) / uniforms.entry, 0.8));
    float alpha = uniforms.entryFloor + (1.0 - uniforms.entryFloor) * entered;
    if (distance < 0.0) { alpha *= max(0.0, 1.0 + distance); }
    if (uniforms.motion < 0.5) { return float3(0.0, 0.0, 1.0); }
    return float3(heat, glow, alpha);
}

/// A glyph's quad, in whole pixels while it rests so every texel lands on exactly one pixel, and
/// lifted a fraction of its line while it lands. A glyph past the reveal is not drawn at all. A
/// fill never lifts: a code span's box and a link's underline arrive a character at a time beside
/// their words, and pieces lifted by different amounts would give a box a ragged edge.
vertex AuroraInkVarying aurora_ink_vertex(
    uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
    constant AuroraInkGlyph *glyphs [[buffer(0)]], constant AuroraInkUniforms &uniforms [[buffer(1)]]) {
    AuroraInkGlyph glyph = glyphs[instanceID];
    float distance = uniforms.progress - 1.0 - glyph.index;

    AuroraInkVarying out;
    out.flags = glyph.flags;
    out.distance = distance;
    out.colour = unpack_unorm4x8_to_float(glyph.colour);
    out.bounds = float4(glyph.texel, glyph.texel + glyph.size);
    out.blur = 0.0;

    if (uniforms.motion > 0.5 && distance < -1.0) {
        out.position = float4(0.0, 0.0, 2.0, 1.0);
        out.texel = float2(0.0);
        return out;
    }

    float remaining = 0.0;
    if (uniforms.motion > 0.5) {
        remaining = uniforms.arrival
            * (1.0 - aurora_ease(max(distance, 0.0) / max(uniforms.landing, 0.001)));
    }
    bool fill = (glyph.flags & aurora_solid_fill) != 0;
    float soft = fill ? 0.0 : remaining * uniforms.softness * glyph.line;
    out.blur = soft;
    float pad = soft > 0.05 ? ceil(soft * 2.0) + 1.0 : 0.0;

    float2 corner = float2(float(vertexID & 1), float((vertexID >> 1) & 1));
    float2 local = -pad + corner * (glyph.size + 2.0 * pad);
    float2 at = glyph.origin + local;
    at.y -= fill ? 0.0 : remaining * uniforms.rise * glyph.line;
    out.texel = glyph.texel + local;

    float2 placed = (at - uniforms.tileOrigin) / uniforms.tileSize;
    out.position = float4(placed.x * 2.0 - 1.0, 1.0 - placed.y * 2.0, 0.0, 1.0);
    return out;
}

/// The coverage of one glyph at one texel, and none of its neighbours': every bitmap in the atlas
/// carries a blank border, and nothing outside its own rectangle is ever read.
static float aurora_coverage(texture2d<float> mono, float2 texel, float4 bounds) {
    constexpr sampler pixel(coord::pixel, filter::linear, address::clamp_to_zero);
    if (texel.x < bounds.x || texel.y < bounds.y || texel.x > bounds.z || texel.y > bounds.w) {
        return 0.0;
    }
    return mono.sample(pixel, texel).r;
}

/// One pixel of one glyph: the text system's own coverage in the colour it would have painted,
/// walked toward the accent by the wave's heat, lit by its band, faded by its entry, and softened
/// for as long as it is still landing. Premultiplied, over a clear ground.
fragment float4 aurora_ink_fragment(
    AuroraInkVarying in [[stage_in]], constant AuroraInkUniforms &uniforms [[buffer(1)]],
    texture2d<float> mono [[texture(0)]], texture2d<float> colour [[texture(1)]]) {
    float3 wave = aurora_wave(in.distance, uniforms);
    float alpha = wave.z;
    if (alpha <= 0.003) { return float4(0.0); }

    if ((in.flags & aurora_solid_fill) != 0) {
        float fill = in.colour.a * alpha;
        return float4(in.colour.rgb * fill, fill);
    }

    if ((in.flags & aurora_colour_glyph) != 0) {
        constexpr sampler pixel(coord::pixel, filter::linear, address::clamp_to_zero);
        float2 texel = in.texel;
        if (texel.x < in.bounds.x || texel.y < in.bounds.y || texel.x > in.bounds.z
            || texel.y > in.bounds.w) {
            return float4(0.0);
        }
        return colour.sample(pixel, texel) * alpha;
    }

    float coverage = aurora_coverage(mono, in.texel, in.bounds);
    if (in.blur > 0.05) {
        float r = in.blur;
        float d = r * 0.7071;
        float soft = coverage * 0.2
            + (aurora_coverage(mono, in.texel + float2(r, 0.0), in.bounds)
                + aurora_coverage(mono, in.texel - float2(r, 0.0), in.bounds)
                + aurora_coverage(mono, in.texel + float2(0.0, r), in.bounds)
                + aurora_coverage(mono, in.texel - float2(0.0, r), in.bounds)) * 0.12
            + (aurora_coverage(mono, in.texel + float2(d, d), in.bounds)
                + aurora_coverage(mono, in.texel - float2(d, d), in.bounds)
                + aurora_coverage(mono, in.texel + float2(d, -d), in.bounds)
                + aurora_coverage(mono, in.texel - float2(d, -d), in.bounds)) * 0.08;
        coverage = soft;
    }
    if (coverage <= 0.002) { return float4(0.0); }

    float3 warmed = aurora_blend(in.colour.rgb, uniforms.edge.rgb, wave.x * 0.86);
    float3 lit = aurora_blend(warmed, uniforms.spark.rgb, wave.y);
    float ink = coverage * in.colour.a * alpha;
    return float4(lit * ink, ink);
}

/// The pen: the light trailing back along the line under the newest words (`kind` 0, drawn before
/// the glyphs) and the lit point of contact on the last one written (`kind` 1, drawn after).
vertex AuroraPenVarying aurora_pen_vertex(
    uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
    constant AuroraInkUniforms &uniforms [[buffer(1)]]) {
    float2 corner = float2(float(vertexID & 1), float((vertexID >> 1) & 1));
    float line = max(uniforms.pen.z, 1.0);
    float2 origin;
    float2 size;
    if (instanceID == 0) {
        float reach = uniforms.trailLength * line;
        origin = float2(uniforms.pen.x - reach, uniforms.pen.y - line * 0.35);
        size = float2(reach + line * 0.5, line * 1.7);
    } else {
        float reach = line * uniforms.nibGlow;
        origin = float2(uniforms.pen.x - reach, uniforms.pen.y - reach * 0.4);
        size = float2(reach * 2.0, line + reach * 0.8);
    }
    float2 point = origin + corner * size;
    AuroraPenVarying out;
    out.local = corner;
    out.kind = float(instanceID);
    float2 placed = (point - uniforms.tileOrigin) / uniforms.tileSize;
    out.position = float4(placed.x * 2.0 - 1.0, 1.0 - placed.y * 2.0, 0.0, 1.0);
    return out;
}

fragment float4 aurora_pen_fragment(
    AuroraPenVarying in [[stage_in]], constant AuroraInkUniforms &uniforms [[buffer(1)]]) {
    float strength = uniforms.pen.w;
    if (strength <= 0.003) { return float4(0.0); }
    if (in.kind < 0.5) {
        float line = max(uniforms.pen.z, 1.0);
        float reach = uniforms.trailLength * line;
        float span = reach + line * 0.5;
        float x = in.local.x * span;
        float behind = clamp((reach - x) / reach, 0.0, 1.0);
        float ahead = clamp((x - reach) / (line * 0.5), 0.0, 1.0);
        float along = (1.0 - behind) * (1.0 - behind) * (1.0 - ahead * ahead);
        float y = (in.local.y - 0.5) * 2.0;
        float across = exp(-y * y * 3.2) * (1.0 - smoothstep(0.7, 1.0, abs(y)));
        float alpha = uniforms.trailPeak * strength * along * across;
        if (alpha <= 0.002) { return float4(0.0); }
        float3 tone = aurora_blend(uniforms.edge.rgb, uniforms.spark.rgb, 0.25 * (1.0 - behind));
        return float4(tone * alpha, alpha);
    }
    float2 centred = in.local * 2.0 - 1.0;
    float radial = length(float2(centred.x * 3.2, centred.y));
    float core = 1.0 - smoothstep(0.0, 0.5, radial);
    float rim = 1.0 - smoothstep(0.6, 1.0, max(abs(centred.x), abs(centred.y)));
    float halo = exp(-radial * 2.4) * 0.45 * rim;
    float alpha = min(0.9, (core * 0.8 + halo) * strength);
    if (alpha <= 0.003) { return float4(0.0); }
    float3 tone = aurora_blend(uniforms.edge.rgb, uniforms.spark.rgb, core * 0.65);
    return float4(tone * alpha, alpha);
}
