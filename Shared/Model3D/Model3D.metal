#include <metal_stdlib>
using namespace metal;

/// The same surface Blender draws: GGX over a Lambert ground, lamps with a size, a room that is
/// one colour, and Blender's own film (`Model3DFilm`). The Linux client's `modelstage.c` holds the
/// same maths, and one changes with the other.
struct ModelLamp {
    float4 place;
    float4 light;
    float4 facing;
    float4 cone;
};

struct ModelFilm {
    float4 into[3];
    float4 back[3];
    float4 curve[2];
};

struct ModelFrame {
    float4x4 view;
    float4x4 shadow_view;
    float4 eye;
    ModelLamp lamps[6];
    ModelFilm film;
    float4 room;
    float4 middle;
    float4 accent;
    float4 counts;
    float4 shade;
};

struct ModelItem {
    float4x4 place;
    float4 turn[3];
    float4 colour;
    float4 glow;
    float4 surface;
    float4 flags;
};

struct ModelCorner {
    float3 at [[attribute(0)]];
    float3 facing [[attribute(1)]];
    float2 spot [[attribute(2)]];
    float4 tint [[attribute(3)]];
};

struct ModelSeen {
    float4 position [[position]];
    float3 where;
    float3 normal;
    float2 uv;
    float4 own;
};

constant bool model_cuts [[function_constant(0)]];
constant bool model_is_clear [[function_constant(1)]];

vertex ModelSeen model_vertex(ModelCorner corner [[stage_in]], constant ModelFrame &frame [[buffer(1)]],
                              constant ModelItem &item [[buffer(2)]]) {
    float4 world = item.place * float4(corner.at, 1.0);
    ModelSeen seen;
    seen.position = frame.view * world;
    seen.where = world.xyz;
    seen.normal = float3x3(item.turn[0].xyz, item.turn[1].xyz, item.turn[2].xyz) * corner.facing;
    seen.uv = corner.spot;
    seen.own = corner.tint;
    return seen;
}

vertex float4 model_shadow_vertex(ModelCorner corner [[stage_in]], constant ModelFrame &frame [[buffer(1)]],
                                  constant ModelItem &item [[buffer(2)]]) {
    return frame.shadow_view * (item.place * float4(corner.at, 1.0));
}

static float3 model_bumped(float3 n, float3 where, float2 uv, float depth, texture2d<float> picture, sampler reads) {
    float3 dx = dfdx(where), dy = dfdy(where);
    float2 ux = dfdx(uv), uy = dfdy(uv);
    float way = sign(ux.x * uy.y - uy.x * ux.y);
    float3 t = (dx * uy.y - dy * ux.y) * way, b = (dy * ux.x - dx * uy.x) * way;
    float most = max(dot(t, t), dot(b, b));
    if (most <= 0.0) return n;
    float share = rsqrt(most);
    float3 m = picture.sample(reads, uv).xyz * 2.0 - 1.0;
    m.xy *= depth;
    return normalize(float3x3(t * share, -b * share, n) * m);
}

/// A place in the world as the key lamp sees it: across and down its picture, and how deep.
static float3 model_spot(float3 where, constant ModelFrame &frame) {
    float4 spot = frame.shadow_view * float4(where, 1.0);
    return spot.w > 0.0 ? float3(float2(spot.x, -spot.y) / spot.w * 0.5 + 0.5, spot.z / spot.w) : float3(-1.0);
}

/// A pixel's own part of a sum shared with the three beside it: the four average to the same number.
static float2 model_shared(float2 own, float2 pixel) {
    float2 side = 0.5 - fmod(floor(pixel), 2.0);
    own += side.x * dfdx(own);
    return own + side.y * dfdy(own);
}

/// How much of the key lamp a place sees: sharp where a thing touches what it shades and softer the
/// farther it stands off, by the lamp's own width. Four neighbouring pixels each ask a quarter of the
/// places and share what they find, so an edge is smooth without a grain. Runs for every pixel, since
/// what a pixel shares has to be there for its neighbours.
static float model_shade(float3 n, float3 where, float2 pixel, constant ModelFrame &frame, depth2d<float> shadow) {
    constexpr sampler reads(filter::nearest, address::clamp_to_edge);
    constexpr sampler weighs(filter::linear, address::clamp_to_edge, compare_func::less_equal);
    float reach = frame.middle.w;
    float3 at = model_spot(where + n * reach * 0.004, frame);
    bool is_seen = all(at.xy >= 0.0) && all(at.xy <= 1.0);
    bool is_turned = dot(n, normalize(frame.lamps[0].place.xyz - where)) > -0.35;
    bool asks = is_seen && is_turned && frame.lamps[0].light.w > 0.0;
    float3 along = normalize(abs(n.y) < 0.9 ? cross(n, float3(0, 1, 0)) : cross(n, float3(1, 0, 0)));
    float3 one = model_spot(where + n * reach * 0.004 + along * reach * 0.02, frame) - at;
    float3 two = model_spot(where + n * reach * 0.004 + cross(n, along) * reach * 0.02, frame) - at;
    float whole = one.x * two.y - one.y * two.x;
    float2 slope = abs(whole) > 1e-12 ? float2(one.z * two.y - one.y * two.z, one.x * two.z - two.x * one.z) / whole : float2(0.0);
    float edge = at.z - 0.0004;
    float A = frame.shade.x, B = frame.shade.y;
    float far = B / (at.z + A);
    float wide = frame.lamps[0].place.w * frame.shade.z / (4.0 * far);
    float2 cell = fmod(floor(pixel), 2.0);
    float turn = cell.x + 2.0 * cell.y;
    float search = min(wide * max(far - frame.shade.w, 0.0) / frame.shade.w, 0.1);
    float2 found = float2(0.0);
    for (int i = 0; asks && i < 16; i++) {
        float u = (float(i) + (turn + 0.5) * 0.25) / 16.0, r = u * sqrt(u) * search, a = float(i) * 2.39996323 + turn * 0.6;
        float2 off = r * float2(cos(a), sin(a));
        float d = shadow.sample(reads, at.xy + off, level(0)), there = B / (d + A);
        if (d < edge + dot(off, slope) && r < max(wide * (far - there) / there, 0.0012)) found += float2(there, 1.0);
    }
    found = model_shared(found, pixel);
    float near = found.y > 0.05 ? found.x / found.y : far;
    float soft = clamp(wide * (far - near) / near, 0.0012, 0.1);
    float lit = is_seen ? 0.0 : 24.0;
    for (int i = 0; asks && i < 24; i++) {
        float r = sqrt((float(i) + (turn + 0.5) * 0.25) / 24.0) * soft, a = float(i) * 2.39996323 + turn * 0.6;
        float2 off = r * float2(cos(a), sin(a));
        lit += found.y < 0.05 ? 1.0 : shadow.sample_compare(weighs, at.xy + off, edge + dot(off, slope));
    }
    float held = is_turned ? clamp(found.y, 0.0, 1.0) : 1.0;
    return mix(1.0, clamp(model_shared(float2(lit / 24.0), pixel).x, 0.0, 1.0), held);
}

static float3 model_mixed(constant float4 *rows, float3 c) {
    return float3(dot(rows[0].xyz, c), dot(rows[1].xyz, c), dot(rows[2].xyz, c));
}

static float3 model_film(float3 c, constant ModelFilm &film) {
    if (film.into[0].w > 0.0) {
        c = model_mixed(film.into, c);
        float3 t = clamp((log2(max(c, float3(1e-10))) + 12.47393) / 16.5, 0.0, 1.0);
        constant float4 *k = film.curve;
        c = ((((((k[0].x * t + k[0].y) * t + k[0].z) * t + k[0].w) * t + k[1].x) * t + k[1].y) * t + k[1].z);
        c = model_mixed(film.back, pow(max(c, 0.0), 2.2));
    }
    c = clamp(c, 0.0, 1.0);
    return select(1.055 * pow(c, 1.0 / 2.4) - 0.055, c * 12.92, c <= 0.0031308);
}

fragment float4 model_fragment(ModelSeen seen [[stage_in]], bool is_front [[front_facing]],
                               constant ModelFrame &frame [[buffer(1)]], constant ModelItem &item [[buffer(2)]],
                               texture2d<float> colour_picture [[texture(0)]],
                               texture2d<float> surface_picture [[texture(1)]],
                               texture2d<float> normal_picture [[texture(2)]],
                               texture2d<float> glow_picture [[texture(3)]], depth2d<float> shadow [[texture(4)]],
                               sampler reads [[sampler(0)]]) {
    const float metal = item.surface.x, rough = item.surface.y;
    float4 base = item.colour * seen.own * colour_picture.sample(reads, seen.uv);
    if (model_cuts && base.a < item.surface.w) discard_fragment();
    float4 skin = surface_picture.sample(reads, seen.uv);
    float m = clamp(metal * skin.b, 0.0, 1.0), p = clamp(rough * skin.g, 0.04, 1.0);
    float3 v = normalize(frame.eye.xyz - seen.where);
    float3 n = normalize(seen.normal);
    if (dot(n, v) < 0.0 && !is_front) n = -n;
    float3 flat = cross(dfdx(seen.where), dfdy(seen.where));
    float large = dot(flat, flat);
    flat = large > 0.0 ? flat / sqrt(large) * (dot(flat, n) < 0.0 ? -1.0 : 1.0) : n;
    if (item.flags.x > 0.0) n = model_bumped(n, seen.where, seen.uv, item.surface.z, normal_picture, reads);
    float nv = clamp(abs(dot(n, v)), 0.001, 1.0), a = p * p;
    float3 dull = base.rgb * (1.0 - m), f0 = mix(float3(0.04), base.rgb, m);
    float4 r = p * float4(-1.0, -0.0275, -0.572, 0.022) + float4(1.0, 0.0425, 1.04, -0.04);
    float bend = min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y;
    float2 fit = float2(-1.04, 1.04) * bend + r.zw;
    float3 room = frame.room.xyz;
    float3 spread = dull * room;
    float3 shine = room * (f0 * fit.x + fit.y);
    float key = model_shade(flat, seen.where, seen.position.xy, frame, shadow);
    for (int i = 0; i < int(frame.counts.x); i++) {
        constant ModelLamp &lamp = frame.lamps[i];
        float3 way = lamp.place.xyz - seen.where;
        float far2 = max(dot(way, way), 1e-12);
        float3 l = way / sqrt(far2);
        float nl = dot(n, l);
        if (nl <= 0.0) continue;
        float ahead = dot(lamp.facing.xyz, -l);
        float falls = mix(1.0, max(ahead, 0.0), lamp.facing.w) * smoothstep(lamp.cone.x, lamp.cone.y, ahead) / far2;
        if (falls <= 0.0) continue;
        if (lamp.light.w > 0.0) falls *= key;
        float3 shines = lamp.light.xyz * falls;
        float3 h = normalize(l + v);
        float nh = max(dot(n, h), 0.0), vh = max(dot(v, h), 0.0);
        float wide = clamp(a + lamp.place.w / sqrt(far2) * 0.25, 0.0, 1.0);
        float d = nh * nh * (wide * wide - 1.0) + 1.0;
        float ggx = wide * wide / (M_PI_F * d * d);
        float k = a * 0.5, vis = 0.25 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k));
        float3 f = f0 + (1.0 - f0) * pow(1.0 - vh, 5.0);
        spread += dull / M_PI_F * (1.0 - f) * nl * shines;
        shine += f * ggx * vis * nl * shines;
    }
    float3 lit = item.glow.xyz * glow_picture.sample(reads, seen.uv).rgb;
    float marked = item.glow.w;
    float edge = pow(1.0 - nv, 2.5);
    float cover = model_is_clear ? base.a : 1.0;
    float solid = clamp(max(cover, max(shine.r, max(shine.g, shine.b)) * frame.counts.y), 0.0, 1.0);
    float3 colour = model_film((spread * cover + shine + lit) * frame.counts.y / max(solid, 0.001), frame.film);
    colour = mix(colour, frame.accent.xyz, marked * (0.24 + 0.66 * edge));
    solid = max(solid, marked * 0.5);
    return float4(colour * solid, solid);
}
