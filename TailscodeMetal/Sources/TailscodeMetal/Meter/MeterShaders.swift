import Foundation
@preconcurrency import Metal

/// The meters' Metal Shading Language, compiled at runtime once per device like the wall's, so the
/// iPhone and the Mac draw from one source and never disagree about how a metallib is packaged.
///
/// One fragment draws a whole meter in a single pass over its drawable: the halo and the head's
/// flare behind, the track with the head's colour washed into it and its empty cells, the projected
/// tail's stripes marching toward where it lands, the fill walking the spectrum with its flowing
/// light, gloss, cells, the flash of what the last rise added, a sweeping glint, a hot core at the
/// head and, at the wall, a crackle along its length; the pace tick over that, and the embers over
/// everything. Geometry arrives in pixels, worked out once on the CPU, so the shader only shades.
enum MeterShaders {
    private static let lock = NSLock()
    /// Safe without isolation because it is only read or written while `lock` is held.
    nonisolated(unsafe) private static var libraries: [UInt64: MTLLibrary] = [:]

    static func library(for device: MTLDevice) -> MTLLibrary? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = libraries[device.registryID] { return cached }
        let options = MTLCompileOptions()
        options.mathMode = .fast
        guard let library = try? device.makeLibrary(source: source, options: options) else { return nil }
        libraries[device.registryID] = library
        return library
    }

    static let maxSparks = 10

    static let source = """
        #include <metal_stdlib>
        using namespace metal;

        struct MeterUniforms {
            float4 canvas;
            float4 body;
            float4 fill;
            float4 tickMark;
            float4 tail;
            float4 chip;
            float4 motion;
            float4 heat;
            float4 style;
            float4 track;
            float4 ground;
            float4 tickInk;
            float4 head;
            float4 extent;
            float4 headColor;
            float4 sparks[\(maxSparks)];
        };

        struct MeterOut {
            float4 position [[position]];
        };

        struct MeterSample {
            float2 p;
            float along;
            float across;
            float length;
            float dTrack;
            float dFill;
            float3 local;
            float3 onward;
            float3 headColor;
        };

        constant float tau = 6.2831853;

        static float4 over(float4 top, float4 bottom) {
            return top + bottom * (1.0 - top.a);
        }

        static float hash21(float2 p) {
            p = fract(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return fract(p.x * p.y);
        }

        static float noise(float2 p) {
            float2 i = floor(p);
            float2 f = fract(p);
            float2 w = f * f * (3.0 - 2.0 * f);
            float a = hash21(i);
            float b = hash21(i + float2(1.0, 0.0));
            float c = hash21(i + float2(0.0, 1.0));
            float d = hash21(i + float2(1.0, 1.0));
            return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
        }

        static float capsule(float2 p, float from, float to, float y, float radius) {
            float2 q = p - float2(clamp(p.x, from, to), y);
            return length(q) - radius;
        }

        static float edgeFade(float2 p, constant MeterUniforms& u) {
            float inside = min(min(p.x, u.extent.x - p.x), min(p.y, u.extent.y - p.y));
            return smoothstep(0.0, u.extent.z, inside);
        }

        static float notchMask(float along, float length, float cells, float scale, float aa) {
            if (cells < 1.0) return 0.0;
            float width = length / cells;
            float k = along / width;
            if (k < 0.5 || k > cells - 0.5) return 0.0;
            float f = fract(k);
            float distance = min(f, 1.0 - f) * width;
            return 1.0 - smoothstep(0.45 * scale, 0.45 * scale + aa, distance);
        }

        static float4 shadeBody(MeterSample s, constant MeterUniforms& u) {
            float scale = u.canvas.x;
            float cells = u.canvas.z;
            bool dark = u.canvas.w > 0.5;
            float thick = u.body.w;
            float aa = 0.9;
            float fill = u.fill.x;
            float fillEnd = u.fill.y;
            float heat = u.heat.x;
            float breath = u.heat.y;
            float overload = u.heat.z;
            float time = u.heat.w;
            float3 white = float3(1.0);
            bool hasFill = fill > 0.0005;
            float4 color = float4(0.0);

            if (hasFill) {
                float glow = u.style.x * breath;
                float outside = max(s.dFill, 0.0);
                float spread = thick * (0.5 + 0.3 * heat);
                float halo = glow * 0.85 * exp(-(outside * outside) / (spread * spread));
                float flareDistance = length(s.p - u.head.xy);
                float flareRadius = thick * (0.6 + 0.6 * heat);
                float flare = heat * (dark ? 0.6 : 0.35) * breath
                    * exp(-(flareDistance * flareDistance) / (flareRadius * flareRadius));
                float alpha = saturate(halo + flare) * edgeFade(s.p, u);
                float3 tint = mix(s.local, s.headColor, saturate(flare / (alpha + 0.0001)));
                color = float4(tint * alpha, alpha);
            }

            float trackAlpha = saturate(0.5 - s.dTrack / aa);
            if (trackAlpha > 0.0) {
                float4 track = float4(u.track.rgb * u.track.a, u.track.a);
                float wash = hasFill ? u.style.y : 0.0;
                track = over(float4(s.headColor * wash, wash), track);
                float notch = notchMask(s.along, s.length, cells, scale, aa);
                track *= 1.0 - (dark ? 0.7 : 0.6) * notch;
                color = over(track * trackAlpha, color);

                if (u.tail.y > u.tail.x) {
                    float into = smoothstep(u.tail.x - aa, u.tail.x + aa, s.along)
                        * (1.0 - smoothstep(u.tail.y - aa, u.tail.y + aa, s.along));
                    float pitch = 5.5 * scale;
                    float slant = (s.along + s.across) * 0.70710678;
                    float f = fract(slant / pitch - u.tail.w);
                    float distance = abs(f - 0.5) * pitch;
                    float stripe = 1.0 - smoothstep(1.25 * scale - 0.5 * aa, 1.25 * scale + 0.5 * aa, distance);
                    float alpha = stripe * into * trackAlpha * u.tail.z;
                    color = over(float4(s.onward * alpha, alpha), color);
                }
            }

            float fillAlpha = hasFill ? saturate(0.5 - s.dFill / aa) : 0.0;
            if (fillAlpha > 0.0) {
                float v = saturate(0.5 - s.across / thick);
                float3 c = s.local;

                float flow = u.motion.y;
                float band = 0.5 + 0.5 * cos(tau * (s.along / u.style.w - u.motion.x));
                band = band * band * band * band;
                float shimmer = noise(float2(s.along / (thick * 0.9) - time * 2.2, s.across / (thick * 0.6) + time * 0.7));
                c = c * (1.0 + flow * (0.34 * band + 0.22 * (shimmer - 0.5))) + white * flow * 0.12 * band;

                c = mix(c, white, u.style.z * (1.0 - smoothstep(0.0, 0.55, v)));
                c = mix(c, float3(0.0), (dark ? 0.14 : 0.07) * smoothstep(0.55, 1.0, v));

                float coreDistance = max(u.head.z - s.along, 0.0);
                float core = exp(-(coreDistance * coreDistance) / (thick * thick * 0.36));
                c = mix(c, white, core * (0.12 + 0.48 * heat));

                if (u.chip.z > 0.0) {
                    float span = smoothstep(u.chip.x - aa, u.chip.x + aa, s.along)
                        * (1.0 - smoothstep(u.chip.y - aa, u.chip.y + aa, s.along));
                    c = mix(c, white, 0.85 * u.chip.z * span);
                }

                if (u.motion.z > -10000.0) {
                    float distance = (s.along - u.motion.z) - s.across * 0.75;
                    float width = thick * 1.3;
                    float glint = exp(-(distance * distance) / (width * width)) * u.motion.w;
                    c += white * glint * 0.95;
                }

                float notch = notchMask(s.along, s.length, cells, scale, aa);
                fillAlpha *= 1.0 - 0.8 * notch;

                if (overload > 0.0) {
                    float wander = noise(float2(s.along / (thick * 1.4) + time * 6.0, time * 3.7));
                    float line = (wander - 0.5) * thick * 0.8;
                    float distance = abs(s.across - line);
                    float burst = noise(float2(time * 7.0, s.along / (thick * 4.0)));
                    float flicker = smoothstep(0.58, 0.68, burst);
                    float width = 0.55 * scale;
                    float arc = exp(-(distance * distance) / (width * width)) * flicker * overload;
                    c = mix(c, white, saturate(arc));
                    c += s.headColor * 0.35 * arc;
                }

                color = over(float4(saturate(c) * fillAlpha, fillAlpha), color);
            }
            return color;
        }

        static bool nearBody(float2 p, float dTrack, constant MeterUniforms& u) {
            float reach = u.body.w * (1.6 + 1.0 * u.heat.x);
            return dTrack <= reach || length(p - u.head.xy) <= reach * 1.4;
        }

        static float4 shadeSparks(float4 color, MeterSample s, constant MeterUniforms& u) {
            int count = int(u.head.w);
            if (count <= 0) return color;
            bool dark = u.canvas.w > 0.5;
            float fade = edgeFade(s.p, u);
            float3 ember = dark ? mix(s.headColor, float3(1.0), 0.55) : s.headColor;
            for (int index = 0; index < count; index++) {
                float4 spark = u.sparks[index];
                float2 delta = s.p - spark.xy;
                float radius = spark.z;
                if (abs(delta.x) > radius * 4.5 || abs(delta.y) > radius * 4.5) continue;
                float glow = spark.w * fade * exp(-dot(delta, delta) / (radius * radius * 2.2));
                if (dark) {
                    color.rgb += ember * glow;
                    color.a = saturate(color.a + glow * (1.0 - color.a));
                } else {
                    color = over(float4(ember * glow, glow), color);
                }
            }
            return color;
        }

        vertex MeterOut meter_vertex(uint vid [[vertex_id]]) {
            float2 p = float2(float((vid << 1) & 2), float(vid & 2));
            MeterOut out;
            out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
            return out;
        }

        fragment float4 meter_bar_fragment(
            MeterOut in [[stage_in]], constant MeterUniforms& u [[buffer(0)]],
            texture2d<float> walk [[texture(0)]])
        {
            constexpr sampler smp(filter::linear, address::clamp_to_edge);
            float2 p = in.position.xy;
            float x0 = u.body.x;
            float y = u.body.y;
            float span = u.body.z;
            float thick = u.body.w;
            float radius = thick * 0.5;
            float fill = u.fill.x;
            MeterSample s;
            s.p = p;
            s.along = p.x - x0;
            s.across = y - p.y;
            s.length = span;
            s.dTrack = capsule(p, x0 + radius, x0 + span - radius, y, radius);
            s.headColor = u.headColor.rgb;
            float4 color = float4(0.0);
            if (nearBody(p, s.dTrack, u)) {
                s.dFill = fill > 0.0005
                    ? capsule(p, x0 + radius, x0 + max(u.fill.y - radius, radius), y, radius) : 100000.0;
                float at = clamp(min(s.along / span, fill), 0.0, 1.0);
                s.local = walk.sample(smp, float2(at, 0.5)).rgb;
                bool striped = u.tail.y > u.tail.x && s.dTrack < 1.0
                    && s.along > u.tail.x - 1.0 && s.along < u.tail.y + 1.0;
                s.onward = striped
                    ? walk.sample(smp, float2(clamp(s.along / span, 0.0, 1.0), 0.5)).rgb : s.local;
                color = shadeBody(s, u);
            }

            if (u.tickMark.x >= 0.0) {
                float aa = 0.9;
                float2 q = abs(p - float2(u.tickMark.x, y)) - u.tickMark.yz;
                float box = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
                float ring = saturate(0.5 - (box - u.canvas.x) / aa) * u.tickMark.w;
                float ink = saturate(0.5 - box / aa) * u.tickMark.w;
                color = over(float4(u.ground.rgb * ring, ring), color);
                color = over(float4(u.tickInk.rgb * ink, ink), color);
            }
            return shadeSparks(color, s, u);
        }

        fragment float4 meter_ring_fragment(
            MeterOut in [[stage_in]], constant MeterUniforms& u [[buffer(0)]],
            texture2d<float> walk [[texture(0)]])
        {
            constexpr sampler smp(filter::linear, address::clamp_to_edge);
            float2 p = in.position.xy;
            float2 centre = u.body.xy;
            float radius = u.body.z;
            float thick = u.body.w;
            float fill = u.fill.x;
            float2 d = p - centre;
            float rho = length(d);
            MeterSample s;
            s.p = p;
            s.across = rho - radius;
            s.length = u.fill.w;
            s.dTrack = abs(rho - radius) - thick * 0.5;
            s.headColor = u.headColor.rgb;
            if (!nearBody(p, s.dTrack, u)) return shadeSparks(float4(0.0), s, u);
            float angle = atan2(d.x, -d.y);
            float turn = angle < 0.0 ? angle / tau + 1.0 : angle / tau;
            s.along = turn * u.fill.w;
            float at = turn;
            bool loop = u.fill.z > 0.5;
            if (fill <= 0.0005) {
                s.dFill = 100000.0;
            } else if (loop || turn <= fill) {
                s.dFill = s.dTrack;
            } else {
                float2 start = centre + float2(0.0, -radius);
                float2 end = centre + radius * float2(sin(tau * fill), -cos(tau * fill));
                float toStart = length(p - start);
                float toEnd = length(p - end);
                s.dFill = min(toStart, toEnd) - thick * 0.5;
                at = toStart < toEnd ? 0.0 : fill;
            }
            if (loop) {
                float3 walked = walk.sample(smp, float2(min(turn / 0.9, 1.0), 0.5)).rgb;
                float3 first = walk.sample(smp, float2(0.0, 0.5)).rgb;
                s.local = turn < 0.9 ? walked : mix(walked, first, (turn - 0.9) / 0.1);
            } else {
                s.local = walk.sample(smp, float2(clamp(at, 0.0, 1.0), 0.5)).rgb;
            }
            s.onward = s.local;
            float4 color = shadeBody(s, u);
            return shadeSparks(color, s, u);
        }
        """
}
