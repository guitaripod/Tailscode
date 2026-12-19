#include <metal_stdlib>
using namespace metal;

/// One mote, byte for byte `HoldingMotePacking.Mote`: where it is and how big in the row's points,
/// how lit, and in `look` its tint toward the model's ink and how far its light spills.
struct HoldingMote {
    float4 place;
    float4 look;
};

/// The row's size in points and the two inks, byte for byte `HoldingMotePacking.Uniforms`.
struct HoldingUniforms {
    float2 size;
    float2 pad;
    float4 ink;
    float4 model;
};

struct HoldingVarying {
    float4 position [[position]];
    float2 local;
    float radius;
    float reach;
    float alpha;
    float tint;
    float glow;
};

/// Each mote is one instanced quad, as large as its body and the light it spills, placed in the
/// row's points and carried into clip space. Nothing here moves anything: Core's `CleanMotes`
/// placed every mote for this frame.
vertex HoldingVarying holding_mote_vertex(
    uint vid [[vertex_id]], uint iid [[instance_id]], constant HoldingMote *motes [[buffer(0)]],
    constant HoldingUniforms &uniforms [[buffer(1)]]) {
    HoldingMote mote = motes[iid];
    float reach = mote.place.z * (1.0 + mote.look.y * 2.6) + 1.0;
    float2 corner = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
    float2 point = mote.place.xy + corner * reach;
    HoldingVarying out;
    out.position = float4(
        point.x / uniforms.size.x * 2.0 - 1.0, 1.0 - point.y / uniforms.size.y * 2.0, 0.0, 1.0);
    out.local = corner * reach;
    out.radius = mote.place.z;
    out.reach = reach;
    out.alpha = mote.place.w;
    out.tint = mote.look.x;
    out.glow = mote.look.y;
    return out;
}

/// A soft disc with an antialiased edge half a point wide, and a gaussian halo as strong as the
/// mote's glow that is spent before the quad's edge, in the label's ink turning to the model's. A
/// dark ink spills less light than a bright one, since a dark halo on a light page reads as a
/// smudge rather than a glow. Premultiplied over a clear background.
fragment float4 holding_mote_fragment(
    HoldingVarying in [[stage_in]], constant HoldingUniforms &uniforms [[buffer(1)]]) {
    float distance = length(in.local);
    float body = 1.0 - smoothstep(in.radius - 0.5, in.radius + 0.5, distance);
    float3 color = mix(uniforms.ink.rgb, uniforms.model.rgb, in.tint);
    float bright = dot(color, float3(0.2126, 0.7152, 0.0722));
    float spread = distance / (in.reach * 0.5);
    float halo = in.glow * exp(-spread * spread) * 0.55 * mix(0.35, 1.0, bright);
    float alpha = in.alpha * clamp(body + halo, 0.0, 1.0);
    return float4(color * alpha, alpha);
}
