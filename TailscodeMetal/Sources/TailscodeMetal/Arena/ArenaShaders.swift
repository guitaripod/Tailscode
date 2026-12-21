import Foundation
@preconcurrency import Metal

/// The arena's Metal Shading Language, compiled at runtime once per device like the wall's.
enum ArenaShaders {
    private static let lock = NSLock()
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

    static let source = #"""
        #include <metal_stdlib>
        using namespace metal;

        struct Frame {
            float2 size;
            float time;
            float heat;
            float4 top;
            float4 bottom;
            float4 light;
            float bloom;
            float scale;
            float2 pad;
        };

        struct FillOut { float4 position [[position]]; };

        vertex FillOut fill_vs(uint vid [[vertex_id]], const device float2 *points [[buffer(0)]],
                               constant Frame &f [[buffer(1)]]) {
            float2 p = points[vid];
            FillOut out;
            out.position = float4(p.x / f.size.x * 2.0 - 1.0, 1.0 - p.y / f.size.y * 2.0, 0.0, 1.0);
            return out;
        }

        fragment float4 stencil_fs() { return float4(0.0); }

        fragment float4 cover_fs(constant float4 &color [[buffer(0)]]) {
            return float4(color.rgb * color.a, color.a);
        }

        struct SpriteIn { float4 shape; float4 color; float4 kind; };
        struct SpriteOut {
            float4 position [[position]];
            float2 local;
            float radius;
            float width;
            float kind;
            float4 color;
        };

        vertex SpriteOut sprite_vs(uint vid [[vertex_id]], uint iid [[instance_id]],
                                   const device SpriteIn *sprites [[buffer(0)]], constant Frame &f [[buffer(1)]]) {
            SpriteIn s = sprites[iid];
            float2 corner = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
            float extent = s.shape.z + s.shape.w * 0.5 + 1.5;
            float2 p = s.shape.xy + corner * extent;
            SpriteOut out;
            out.position = float4(p.x / f.size.x * 2.0 - 1.0, 1.0 - p.y / f.size.y * 2.0, 0.0, 1.0);
            out.local = corner * extent;
            out.radius = s.shape.z;
            out.width = s.shape.w;
            out.kind = s.kind.x;
            out.color = s.color;
            return out;
        }

        fragment float4 sprite_fs(SpriteOut in [[stage_in]]) {
            float d = length(in.local);
            if (in.kind < 0.5) {
                float t = d / max(in.radius, 0.001);
                float a = t < 0.45 ? mix(1.0, 0.4, t / 0.45) : mix(0.4, 0.0, (t - 0.45) / 0.55);
                a = max(a, 0.0);
                a = a * a * (3.0 - 2.0 * a);
                return float4(in.color.rgb * in.color.a * a, 0.0);
            }
            float cover = in.kind < 1.5
                ? saturate(in.radius - d + 0.5)
                : saturate(in.width * 0.5 - abs(d - in.radius) + 0.5);
            float a = in.color.a * cover;
            return float4(in.color.rgb * a, a);
        }

        struct FullOut { float4 position [[position]]; float2 uv; };

        vertex FullOut full_vs(uint vid [[vertex_id]]) {
            float2 uv = float2((vid << 1) & 2, vid & 2);
            FullOut out;
            out.position = float4(uv * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0);
            out.uv = uv;
            return out;
        }

        static float hash21(float2 p) {
            p = fract(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return fract(p.x * p.y);
        }

        fragment float4 backdrop_fs(FullOut in [[stage_in]], constant Frame &f [[buffer(0)]]) {
            float2 uv = in.uv;
            float aspect = f.size.x / f.size.y;
            float3 col = mix(f.top.rgb, f.bottom.rgb, smoothstep(0.0, 1.0, uv.y));
            for (int i = 0; i < 2; i++) {
                float side = i == 0 ? 1.0 : -1.0;
                float2 origin = float2(i == 0 ? 0.16 : 0.84, -0.1);
                float angle = side * 0.38 + sin(f.time * 0.27 + float(i) * 2.3) * 0.24;
                float2 dir = float2(sin(angle), cos(angle));
                float2 p = (uv - origin) * float2(aspect, 1.0);
                float along = dot(p, dir);
                float across = abs(dot(p, float2(dir.y, -dir.x)));
                float width = 0.025 + along * 0.15;
                float reach = smoothstep(0.0, 0.15, along) * exp(-along * 1.1);
                float core = smoothstep(width, 0.0, across);
                float halo = smoothstep(width * 2.4, width * 0.5, across);
                float3 beam = mix(f.light.rgb, float3(1.0), 0.35);
                col += beam * (core * core * 0.7 + halo * 0.18) * reach * (0.1 + 0.18 * f.heat);
            }
            float2 cell = floor(float2(uv.x * 90.0 * aspect / 1.6, uv.y * 60.0));
            float band = smoothstep(0.52, 0.6, uv.y) * smoothstep(0.8, 0.7, uv.y);
            float seat = hash21(cell);
            float2 inCell = fract(float2(uv.x * 90.0 * aspect / 1.6, uv.y * 60.0)) - 0.5;
            float twinkle = 0.5 + 0.5 * sin(f.time * (1.0 + seat * 3.0) + seat * 40.0);
            float dotMask = smoothstep(0.2, 0.05, length(inCell)) * step(0.82, seat);
            col += mix(f.light.rgb, float3(1.0), 0.4) * dotMask * band * twinkle * (0.16 + 0.22 * f.heat);
            float floorGlow = exp(-pow((uv.y - 0.86) * 8.0, 2.0));
            col += f.light.rgb * floorGlow * (0.05 + 0.06 * f.heat);
            float2 c = (uv - 0.5) * float2(1.1, 1.35);
            col *= 1.0 - dot(c, c) * 0.6;
            return float4(max(col, 0.0), 1.0);
        }

        struct TextQuad { float4 place; float4 extent; float4 color; };
        struct TextOut { float4 position [[position]]; float2 uv; };

        vertex TextOut text_vs(uint vid [[vertex_id]], constant TextQuad &q [[buffer(0)]], constant Frame &f [[buffer(1)]]) {
            float2 corner = float2((vid & 1) ? 1.0 : 0.0, (vid & 2) ? 1.0 : 0.0);
            float2 local = (corner - 0.5) * q.extent.xy;
            float c = cos(q.place.z), s = sin(q.place.z);
            float2 p = q.place.xy + float2(c * local.x - s * local.y, s * local.x + c * local.y);
            TextOut out;
            out.position = float4(p.x / f.size.x * 2.0 - 1.0, 1.0 - p.y / f.size.y * 2.0, 0.0, 1.0);
            out.uv = corner;
            return out;
        }

        fragment float4 text_fs(TextOut in [[stage_in]], texture2d<float> glyphs [[texture(0)]],
                                sampler s [[sampler(0)]], constant TextQuad &q [[buffer(0)]]) {
            float a = glyphs.sample(s, in.uv).r * q.color.a;
            return float4(q.color.rgb * a, a);
        }

        static float3 tap(texture2d<float> t, sampler s, float2 uv) { return t.sample(s, uv).rgb; }

        fragment float4 bright_fs(FullOut in [[stage_in]], texture2d<float> src [[texture(0)]],
                                  sampler s [[sampler(0)]], constant float4 &texel [[buffer(0)]]) {
            float2 d = texel.xy;
            float3 c = tap(src, s, in.uv) * 0.5
                + (tap(src, s, in.uv + d * float2(-1, -1)) + tap(src, s, in.uv + d * float2(1, -1))
                   + tap(src, s, in.uv + d * float2(-1, 1)) + tap(src, s, in.uv + d * float2(1, 1))) * 0.125;
            float bright = max(c.r, max(c.g, c.b));
            float knee = 0.35, threshold = texel.z;
            float soft = clamp(bright - threshold + knee, 0.0, 2.0 * knee);
            soft = soft * soft / (4.0 * knee + 1e-4);
            float keep = max(soft, bright - threshold) / max(bright, 1e-4);
            return float4(c * keep, 1.0);
        }

        fragment float4 down_fs(FullOut in [[stage_in]], texture2d<float> src [[texture(0)]],
                                sampler s [[sampler(0)]], constant float4 &texel [[buffer(0)]]) {
            float2 d = texel.xy;
            float3 c = tap(src, s, in.uv) * 0.5
                + (tap(src, s, in.uv + d * float2(-1, -1)) + tap(src, s, in.uv + d * float2(1, -1))
                   + tap(src, s, in.uv + d * float2(-1, 1)) + tap(src, s, in.uv + d * float2(1, 1))) * 0.125;
            return float4(c, 1.0);
        }

        fragment float4 up_fs(FullOut in [[stage_in]], texture2d<float> src [[texture(0)]],
                              sampler s [[sampler(0)]], constant float4 &texel [[buffer(0)]]) {
            float2 d = texel.xy;
            float3 c = tap(src, s, in.uv) * 4.0
                + (tap(src, s, in.uv + float2(d.x, 0)) + tap(src, s, in.uv - float2(d.x, 0))
                   + tap(src, s, in.uv + float2(0, d.y)) + tap(src, s, in.uv - float2(0, d.y))) * 2.0
                + tap(src, s, in.uv + d) + tap(src, s, in.uv - d)
                + tap(src, s, in.uv + float2(d.x, -d.y)) + tap(src, s, in.uv + float2(-d.x, d.y));
            return float4(c / 16.0 * texel.w, 1.0);
        }

        fragment float4 composite_fs(FullOut in [[stage_in]], texture2d<float> scene [[texture(0)]],
                                     texture2d<float> glow [[texture(1)]], sampler s [[sampler(0)]],
                                     constant Frame &f [[buffer(0)]]) {
            float3 c = scene.sample(s, in.uv).rgb + glow.sample(s, in.uv).rgb * f.bloom;
            float3 over = max(c - 0.82, 0.0);
            c = min(c, 0.82) + 0.18 * (1.0 - exp(-over / 0.18));
            float noise = hash21(in.position.xy + fract(f.time) * 17.0) - 0.5;
            return float4(c + noise / 255.0, 1.0);
        }
        """#
}
