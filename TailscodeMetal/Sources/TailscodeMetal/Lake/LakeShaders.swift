import Foundation
@preconcurrency import Metal

/// What the Journal's lake is drawn with: one pass over every pixel for the sky, the land and the
/// water, and a point of light for every change over it. The water is the same sky and land read
/// upside down through a surface that moves, so whatever happens above it happens in it.
enum LakeShaders {
    static func library(for device: MTLDevice) -> MTLLibrary? {
        let options = MTLCompileOptions()
        options.mathMode = .fast
        do {
            return try device.makeLibrary(source: common + sky + land + picture + lights, options: options)
        } catch {
            assertionFailure("lake shaders: \(error)")
            return nil
        }
    }

    private static let common = """
        #include <metal_stdlib>
        using namespace metal;

        struct Lake {
            float4 view;
            float4 state;
            float4 more;
            float4 span;
            float4 ground;
            float4 accent;
            float4 land;
            float4 ripples[4];
        };

        constexpr sampler all_round(coord::normalized, address::repeat, filter::linear);
        constexpr sampler along(coord::normalized, address::clamp_to_edge, filter::linear);

        static float chance(float2 p) {
            float3 q = fract(float3(p.xyx) * 0.1031);
            q += dot(q, q.yzx + 33.33);
            return fract((q.x + q.y) * q.z);
        }

        static float3 rgb(int hex) {
            float3 c = float3((hex >> 16) & 255, (hex >> 8) & 255, hex & 255) / 255.0;
            return c * c;
        }

        static float bell(float x, float middle, float width) {
            float d = (x - middle) / width;
            return exp(-d * d);
        }

        /// Smooth noise along a line, 0 to 1, without the kinks a stretched texture has.
        static float murmur(float x, float seed) {
            float cell = floor(x), t = fract(x);
            t = t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
            return mix(chance(float2(cell, seed)), chance(float2(cell + 1.0, seed)), t);
        }

        /// The hour of the day at `x`, and how light it is then.
        static float hour_at(float x, constant Lake &lake) { return fract(clamp(x, 0.0, 0.99999) * lake.span.x) * 24.0; }
        static float daylight(float hour) { return smoothstep(4.4, 10.8, hour) * (1.0 - smoothstep(15.0, 21.4, hour)); }
        static float twilight(float hour) { return saturate(bell(hour, 6.9, 2.3) + bell(hour, 18.9, 2.5)); }
        """

    private static let sky = """

        /// The curtains that hang over the land while words are written, from the lowest up.
        static float4 aurora(float2 p, float x, float day, constant Lake &lake) {
            float time = lake.more.z, water = lake.land.x;
            float strength = lake.state.w * (0.70 + 0.42 * lake.more.x) * mix(1.0, 0.62, day);
            if (strength < 0.004) { return float4(0); }
            float3 inks[5] = { rgb(0x3FE0C0), rgb(0x3F9BFF), rgb(0x8E62FF), rgb(0xFF58A6), rgb(0xFF9C52) };
            float3 light = float3(0);
            float cover = 0;
            for (int band = 0; band < 3; band++) {
                float b = float(band), turn = b * 2.17;
                float wander = x + 0.035 * sin(x * 7.3 + time * 0.17 + turn) + 0.018 * sin(x * 17.0 - time * 0.23 + turn);
                float foot = water * (0.60 - b * 0.14)
                    + water * (0.105 * sin(x * 4.1 + time * 0.10 + turn) + 0.050 * sin(x * 9.3 - time * 0.13 + turn * 2.0)
                        + 0.020 * sin(x * 21.0 + time * 0.21 + turn * 3.0));
                float up = foot - p.y, tall = water * (0.17 + 0.05 * b) * (0.75 + 0.6 * murmur(wander * 6.0 + time * 0.07, 20.0 + b));
                float veil = smoothstep(-7.0, 13.0, up) * exp(-max(up, 0.0) / tall);
                float where = smoothstep(0.22, 0.74, murmur(wander * 2.7 - time * 0.045 + b * 5.0, 3.0 + b));
                float rays = 0.50 + 0.34 * murmur(wander * 34.0 + time * 0.31, 7.0 + b) + 0.30 * murmur(wander * 92.0 - time * 0.42, 11.0 + b);
                veil *= where * mix(1.0, rays, smoothstep(0.0, tall * 0.5, up));
                float hue = fract(x * 0.46 + b * 0.21 - time * 0.012 + saturate(up / (tall * 2.6)) * 0.42) * 5.0;
                int from = int(hue) % 5, to = (from + 1) % 5;
                float3 ink = mix(inks[from], inks[to], smoothstep(0.0, 1.0, fract(hue)));
                light += ink * veil * (1.0 - 0.16 * b);
                cover += veil * (1.0 - 0.16 * b);
            }
            return float4(light * 1.35, cover) * strength;
        }

        /// The sky of the hour the sun stands at: night at either end of a day and noon in the middle of it.
        static float3 heaven(float2 p, float x, constant Lake &lake, texture2d<float> noise, thread float3 &low) {
            float water = lake.land.x, dark = lake.view.w, time = lake.more.z;
            float v = saturate((water - p.y) / water), hour = hour_at(lake.more.w, lake);
            float beside = exp(-abs(x - lake.more.w) * 2.1);
            float day = daylight(hour), dusk = twilight(hour) * (0.66 + 0.34 * beside);
            float3 nightTop = mix(rgb(0x26346E), rgb(0x060A1C), dark), nightLow = mix(rgb(0x7E8CC4), rgb(0x1B2A55), dark);
            float3 dayTop = mix(rgb(0x5BA9EC), rgb(0x1C5488), dark), dayLow = mix(rgb(0xDDF1FA), rgb(0x78AAC4), dark);
            float3 warm = mix(rgb(0xFFB27C), rgb(0xF08A52), dark), rose = mix(rgb(0xF39BC0), rgb(0x9C4F86), dark);
            float climb = pow(v, 0.72);
            float3 night = mix(nightLow, nightTop, climb), noon = mix(dayLow, dayTop, climb);
            float3 color = mix(night, noon, day);
            color = mix(color, rose, dusk * bell(v, 0.40, 0.32) * 0.66);
            color = mix(color, warm, dusk * exp(-v * 4.0) * 0.90);
            low = mix(mix(nightLow, dayLow, day), warm, dusk * 0.66);
            float quiet = 1.0 - day;
            float cloud = noise.sample(all_round, float2(x * 1.1 + time * 0.0016, v * 1.5)).r;
            float streak = noise.sample(all_round, float2(x * 0.7 - time * 0.0011, v * 4.6 + 0.3)).g;
            float haze = smoothstep(0.56, 0.86, cloud * 0.55 + streak * 0.55) * smoothstep(0.02, 0.22, v) * (1.0 - v * 0.7);
            color = mix(color, low * 1.12 + 0.015, haze * (0.34 + 0.22 * dusk));
            float2 cell = floor(p / 13.0), inside = fract(p / 13.0) - 0.5;
            float seed = chance(cell);
            if (seed > 0.72) {
                float2 off = (float2(chance(cell + 7.1), chance(cell + 3.7)) - 0.5) * 0.7;
                float size = 0.035 + 0.06 * fract(seed * 91.7);
                float star = 1.0 - smoothstep(size * 0.4, size, length(inside - off));
                star *= 0.62 + 0.38 * sin(time * (0.6 + fract(seed * 37.0) * 1.5) + seed * 60.0);
                color += star * quiet * quiet * smoothstep(0.12, 0.5, v) * (0.9 - haze) * mix(0.75, 1.0, dark);
            }
            float4 veil = aurora(p, x, day, lake);
            float3 over = color + veil.rgb * 0.95;
            float3 stained = mix(color, veil.rgb / max(veil.a, 0.001), saturate(veil.a * 0.74));
            return mix(mix(stained, over, 0.45), over, dark);
        }

        /// Where the sun stands: one arc for each day, and it is a moon while the hour is dark.
        static float2 sun_at(constant Lake &lake) {
            float x = lake.more.w, along = fract(clamp(x, 0.0, 0.9999) * lake.span.x);
            float low = lake.land.x * 0.76, high = max(lake.land.w + 24.0, lake.land.x * 0.24);
            return float2(x * lake.view.x, mix(low, min(high, low - 30.0), pow(sin(along * M_PI_F), 0.85)));
        }

        static float3 sun_ink(constant Lake &lake) {
            float hour = hour_at(lake.more.w, lake);
            float3 noon = rgb(0xFFF3D2), low = rgb(0xFFB066), moon = rgb(0xDDE6FF);
            return mix(mix(moon, noon, daylight(hour)), low, twilight(hour) * 0.8);
        }

        static float3 with_sun(float3 color, float2 p, constant Lake &lake) {
            float2 at = sun_at(lake);
            float hour = hour_at(lake.more.w, lake), day = saturate(daylight(hour) + twilight(hour));
            float away = length(p - at), radius = mix(9.5, 13.0, day) * (1.0 + 0.16 * lake.span.w);
            float shown = 1.0 - max(lake.state.z * 0.65, lake.more.y * 0.8);
            float3 ink = sun_ink(lake);
            float glow = exp(-away / 26.0) * 0.55 + exp(-away / 84.0) * mix(0.10, 0.26, day);
            color += ink * glow * shown * mix(0.62, 0.86, lake.view.w);
            float disc = 1.0 - smoothstep(radius - 0.8, radius + 0.8, away);
            float bite = 1.0 - smoothstep(radius * 0.86, radius * 0.98, length(p - at - float2(radius * 0.52, -radius * 0.28)));
            disc *= mix(1.0 - bite * 0.93, 1.0, smoothstep(0.1, 0.5, day));
            return mix(color, ink * 1.15, disc * shown);
        }
        """

    private static let land = """

        /// The three ridges at `x`, far to near, in points over the water.
        static float3 heights(float x, constant Lake &lake, texture2d<float> profile) {
            float3 now = profile.sample(along, float2(x, 0.25)).rgb, was = profile.sample(along, float2(x, 0.75)).rgb;
            return mix(was, now, lake.state.y) * lake.state.x * lake.land.y;
        }

        /// The trees along a crest, so the shore is never a ruled line.
        static float trees(float px, float room, float seed) {
            float tall = 0.0;
            for (int row = 0; row < 2; row++) {
                float wide = row == 0 ? 3.4 : 5.3;
                float cell = floor(px / wide + seed * 3.1), at = fract(px / wide + seed * 3.1);
                float own = chance(float2(cell, seed + float(row) * 9.0));
                float spire = 1.0 - abs(at - 0.5) * 2.0;
                tall = max(tall, spire * own * own * (row == 0 ? 6.0 : 9.5));
            }
            return tall * room;
        }

        /// Sky and land at `p`, over the water.
        static float3 world(float2 p, constant Lake &lake, texture2d<float> profile, texture2d<float> noise, float soft) {
            float x = p.x / lake.view.x, water = lake.land.x, dark = lake.view.w;
            float3 low;
            float3 color = with_sun(heaven(p, x, lake, noise, low), p, lake);
            float3 tall = heights(x, lake, profile);
            float reach = 5.0 / lake.view.x;
            float3 lean = (heights(x + reach, lake, profile) - heights(x - reach, lake, profile)) / 10.0;
            float2 sun = sun_at(lake);
            float near_sun = exp(-length(p - sun) / 150.0);
            float3 ink = sun_ink(lake), slate = mix(rgb(0x3C5478), rgb(0x0A1226), dark);
            float day = daylight(hour_at(lake.more.w, lake)), up = water - p.y;
            float shares[3] = { 0.34, 0.60, 0.90 };
            for (int ridge = 0; ridge < 3; ridge++) {
                float seed = float(ridge) * 17.0 + 3.0;
                float wood = ridge == 0 ? 0.0 : (ridge == 1 ? 0.45 : 1.0) * smoothstep(0.0, 0.5, lake.state.x);
                wood *= 1.0 - 0.86 * smoothstep(0.10, 0.42, tall[ridge] / lake.land.y);
                float under = tall[ridge] + trees(p.x, wood, seed) - up;
                float cover = smoothstep(-soft, soft, under);
                if (cover <= 0.0) { continue; }
                float3 stone = mix(low, slate, shares[ridge] * mix(0.86, 1.0, dark));
                float grain = noise.sample(all_round, float2(p.x * 0.006, up * 0.012 + seed)).g - 0.5;
                float fold = noise.sample(all_round, float2(p.x * 0.017 + up * 0.006 * sign(lean[ridge]), up * 0.0045 + seed * 0.7)).r - 0.5;
                float facing = clamp(lean[ridge] * clamp((p.x - sun.x) / 70.0, -1.0, 1.0) * -0.42, -1.0, 1.0) + fold * 1.5;
                stone *= 1.0 + grain * 0.22 + facing * (0.10 + 0.10 * float(ridge)) * smoothstep(0.0, 26.0, under);
                stone += low * max(facing, 0.0) * 0.045 * (0.35 + day) * smoothstep(0.0, 30.0, up);
                stone = mix(stone, low, 0.42 * exp(-up / (lake.land.y * 0.16)) * (1.0 - 0.45 * shares[ridge]));
                float rim = exp(-max(tall[ridge] - up, 0.0) / 6.0);
                stone += ink * rim * near_sun * (0.55 - 0.10 * float(ridge)) + low * rim * 0.10 * (0.4 + day);
                stone += ink * near_sun * 0.05;
                color = mix(color, stone, cover);
            }
            return color;
        }
        """

    private static let picture = """

        struct Corner { float4 at [[position]]; };

        vertex Corner lake_corner(uint index [[vertex_id]]) {
            float2 at = float2((index << 1) & 2, index & 2);
            return { float4(at * float2(2, -2) + float2(-1, 1), 0, 1) };
        }

        fragment half4 lake_look(Corner corner [[stage_in]], constant Lake &lake [[buffer(0)]],
                                 texture2d<float> profile [[texture(0)]], texture2d<float> noise [[texture(1)]]) {
            float2 p = corner.at.xy / lake.view.z;
            float water = lake.land.x, height = lake.view.y, dark = lake.view.w, time = lake.more.z;
            float x = p.x / lake.view.x, soft = 0.6 / lake.view.z;
            float3 low;
            float2 unused = float2(p.x, water);
            heaven(unused, x, lake, noise, low);
            float3 color;
            float depth = (p.y - water) / max(height - water, 1.0);
            if (depth <= 0.0) {
                color = world(p, lake, profile, noise, soft);
            } else {
                float calm = 1.0 - 0.72 * lake.span.z;
                float far = depth * (height - water);
                float swell = noise.sample(all_round, float2(p.x * 0.0022 + time * 0.006, far * 0.030 / (0.35 + depth) - time * 0.035)).r - 0.5;
                float chop = noise.sample(all_round, float2(p.x * 0.009 - time * 0.011, far * 0.085 / (0.30 + depth) + time * 0.05)).g - 0.5;
                float2 push = float2(swell * 26.0 + chop * 11.0, swell * 14.0 + chop * 7.0) * (0.12 + depth) * calm;
                float shine = 0.0;
                for (int index = 0; index < 4; index++) {
                    float4 drop = lake.ripples[index];
                    if (drop.w <= 0.0) { continue; }
                    float2 from = (p - drop.xy * lake.view.xy) * float2(1.0, 2.6);
                    float reach = length(from), front = drop.z * 96.0;
                    float ring = sin((reach - front) * 0.24) * exp(-abs(reach - front) / 26.0) * exp(-drop.z * 1.7) * drop.w;
                    push += normalize(from + 0.001) * ring * 11.0;
                    shine += ring;
                }
                float2 mirrored = float2(clamp(p.x + push.x, 0.5, lake.view.x - 0.5), water - far * 1.18 + push.y - 0.5);
                color = world(float2(mirrored.x, clamp(mirrored.y, 1.0, water - 0.5)), lake, profile, noise, soft + depth * 2.4);
                float3 deep = mix(rgb(0x3F6A92), rgb(0x050B18), dark);
                color = mix(color * mix(0.94, 0.80, dark), deep, 0.12 + 0.20 * depth);
                float glint = smoothstep(0.62, 0.90, noise.sample(all_round, float2(p.x * 0.0052 + time * 0.012, far * 0.13 / (0.35 + depth) + time * 0.03)).r);
                float2 sun = sun_at(lake);
                float path = exp(-abs(p.x - sun.x) / (9.0 + 74.0 * depth));
                color += sun_ink(lake) * glint * path * (0.85 - 0.45 * depth) * (1.0 - lake.state.z * 0.6);
                color += low * glint * 0.10 * calm + low * saturate(shine) * 0.35;
                color += low * 0.35 * exp(-far / 1.6);
            }
            float mist = lake.state.z;
            if (mist > 0.01) {
                float bank = noise.sample(all_round, float2(p.x * 0.0021 + time * 0.010, p.y * 0.0045)).r * 0.65
                    + noise.sample(all_round, float2(p.x * 0.0052 - time * 0.016, p.y * 0.011 + 0.4)).g * 0.45;
                float lie = exp(-pow(abs(p.y - water) / (water * 0.44), 2.0));
                float thick = saturate(mist * lie * (0.35 + 1.05 * smoothstep(0.30, 0.78, bank)));
                color = mix(color, mix(low, float3(1), mix(0.24, 0.05, dark)), thick * 0.88);
            }
            float grey = dot(color, float3(0.30, 0.59, 0.11));
            color = mix(color, float3(grey) * mix(0.92, 0.70, dark) * float3(0.94, 0.98, 1.06), lake.more.y * 0.74);
            float3 ground = lake.ground.rgb * lake.ground.rgb;
            color = mix(color, ground, smoothstep(lake.land.z, 1.0, p.y / height));
            float3 shown = sqrt(max(color, 0.0));
            shown += (chance(corner.at.xy + fract(time) * 61.0) - 0.5) / 255.0 * 1.6;
            return half4(half3(shown), 1);
        }
        """

    private static let lights = """

        struct Light { float4 at; };
        struct Spark { float4 at [[position]]; float2 inside; float3 ink; float strength; };

        vertex Spark lake_spark(uint corner [[vertex_id]], uint index [[instance_id]],
                                constant Lake &lake [[buffer(0)]], const device Light *lights [[buffer(1)]]) {
            bool mirrored = index & 1;
            Light light = lights[index >> 1];
            float x = light.at.x, water = lake.land.x;
            float up = light.at.y * lake.land.y * lake.state.x;
            float2 middle = float2(x * lake.view.x, mirrored ? water + up * 0.86 + 2.0 : water - up);
            float2 inside = float2(corner & 1, corner >> 1) * 2.0 - 1.0;
            float size = light.at.z * 7.5;
            float2 place = middle + inside * float2(size, mirrored ? size * 2.3 : size);
            place.x += mirrored ? sin(lake.more.z * 1.3 + x * 90.0 + inside.y * 2.0) * 1.4 : 0.0;
            float night = 1.0 - daylight(hour_at(lake.more.w, lake));
            float held = lake.span.w * exp(-abs(x - lake.more.w) * lake.view.x / 16.0);
            float flicker = 0.84 + 0.16 * sin(lake.more.z * (0.7 + fract(x * 71.0) * 1.1) + x * 300.0);
            float shown = smoothstep(0.55 + 0.3 * x, 0.75 + 0.3 * x, lake.state.x) * lake.state.y * (1.0 - lake.state.z * 0.8);
            Spark spark;
            spark.at = float4(place / lake.view.xy * float2(2, -2) + float2(-1, 1), 0, 1);
            spark.inside = inside;
            spark.ink = light.at.w > 0.5 ? rgb(0xFF6A4A) : rgb(0xFFDCA0);
            spark.strength = shown * flicker * (mix(0.52, 1.12, night) + held * 1.1) * (mirrored ? 0.30 : 1.0) * (1.0 - lake.more.y);
            return spark;
        }

        fragment half4 lake_spark_look(Spark spark [[stage_in]]) {
            float away = length(spark.inside);
            float core = exp(-away * away * 34.0), halo = exp(-away * away * 5.0) * 0.26;
            float light = (core + halo) * spark.strength * (1.0 - smoothstep(0.8, 1.0, away));
            return half4(half3(sqrt(spark.ink) * light), half(light * 0.35));
        }
        """
}
