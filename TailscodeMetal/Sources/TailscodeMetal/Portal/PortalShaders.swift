import Foundation
@preconcurrency import Metal

/// What a portal is drawn with. Its air is a fluid that is really solved, a few thousand cells of it, so what
/// winds round the opening is carried, folded and torn as smoke is and a finger stirs it; the opening itself is
/// worked out for every pixel over that; and its sparks are carried by the same air.
///
/// Every ink is laid on as a density and only turned into colour at the end: light added on a dark ground, light
/// taken away on a light one, which is what makes one drawing right on both.
enum PortalShaders {
    static func library(for device: MTLDevice) -> MTLLibrary? {
        let options = MTLCompileOptions()
        options.mathMode = .fast
        do {
            return try device.makeLibrary(source: common + air + look + motes, options: options)
        } catch {
            assertionFailure("portal shaders: \(error)")
            return nil
        }
    }

    private static let common = """
        #include <metal_stdlib>
        using namespace metal;

        struct Portal {
            float4 view;
            float4 box;
            float4 shape;
            float4 well;
            float4 air;
            float4 show;
            float4 dust;
            float4 light;
            float4 blow;
            float4 temper;
            float4 wind;
            float4 ground;
            float4 inks[3];
            float4 hot;
            float4 ember;
            float4 finger;
            float4 ripples[4];
            float4 pictures;
        };

        constexpr sampler near_edge(coord::normalized, address::clamp_to_edge, filter::linear);
        constexpr sampler all_round(coord::normalized, address::repeat, filter::linear);
        constexpr sampler picked(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);

        static float2 turned(float2 p, float angle) {
            float s = sin(angle), c = cos(angle);
            return float2(p.x * c - p.y * s, p.x * s + p.y * c);
        }

        static float hash(float2 p) {
            float3 q = fract(float3(p.xyx) * 0.1031);
            q += dot(q, q.yzx + 33.33);
            return fract((q.x + q.y) * q.z);
        }

        static float4 clouds(texture2d<float> noise, float2 at) {
            return noise.sample(all_round, at) * 0.56 + noise.sample(all_round, at * 2.0 + 0.37).yzwx * 0.29
                + noise.sample(all_round, at * 4.0 + 0.71).zwxy * 0.15;
        }

        /// How far outside the opening a place is, negative inside, in points.
        static float outside(float2 rel, float2 half_size, float corner) {
            float2 q = abs(rel) - half_size + corner;
            return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
        }

        /// How far out a place lies, 0 in the middle and 1 on the edge, without the creases a rectangle's own
        /// distance has along its diagonals.
        static float share_out(float2 rel, float2 half_size, float corner) {
            float square = 1.0 - clamp(corner / max(min(half_size.x, half_size.y), 1.0), 0.0, 1.0);
            float power = mix(2.0, 7.0, square * square);
            float2 q = abs(rel) / max(half_size, 1.0);
            return pow(pow(q.x, power) + pow(q.y, power), 1.0 / power);
        }

        static float2 outward(float2 rel, float2 half_size) {
            float2 lean = rel / max(half_size * half_size, 1.0);
            return lean / max(length(lean), 1e-5);
        }

        """

    private static let air = """
        /// The air carried along by itself, and driven: round the opening and into it, up from where the words are,
        /// by a finger, and by whatever struck it.
        kernel void portal_flow(
            constant Portal& u [[buffer(0)]], texture2d<float> was [[texture(0)]],
            texture2d<float, access::write> now [[texture(1)]], texture2d<float> noise [[texture(2)]],
            uint2 cell [[thread_position_in_grid]])
        {
            if (any(cell >= uint2(now.get_width(), now.get_height()))) return;
            float2 size = float2(now.get_width(), now.get_height());
            float2 uv = (float2(cell) + 0.5) / size, at = uv * u.view.xy;
            float step = u.well.z;
            float2 going = was.sample(near_edge, uv).xy;
            going = was.sample(near_edge, uv - going * step / u.view.xy).xy * exp(-step * 0.7);

            float2 rel = at - u.box.xy, half_size = u.box.zw;
            float gap = outside(rel, half_size, u.shape.x);
            float2 out = outward(rel, half_size), round = float2(-out.y, out.x);
            float angle = atan2(rel.y / max(half_size.y, 1.0), rel.x / max(half_size.x, 1.0)) / (2.0 * M_PI_F);
            float4 gust = noise.sample(all_round, float2(angle * 2.0 - u.shape.w * 0.03, u.shape.w * 0.07 + u.well.w));
            float ring = exp(-gap * gap / (2.0 * 30.0 * 30.0));
            float2 driven = round * u.air.x * (0.35 + 1.3 * gust.x) - out * (u.air.y * (0.3 + 1.4 * gust.y))
                + out * (gust.z - 0.5) * abs(u.air.x) * 1.1;
            going += (driven - going) * ring * (1.0 - exp(-step * 5.0));

            if (u.pictures.x > 0.01) {
                float2 home = u.box.xy - at;
                float reach = length(home);
                going += (home / max(reach, 1.0) * min(reach * 5.0, 1300.0) + float2(-home.y, home.x) / max(reach, 1.0) * u.air.x * 1.6 - going)
                    * u.pictures.x * (1.0 - exp(-step * 14.0));
            }

            float2 curl = noise.sample(all_round, at / 620.0 + float2(0.0, u.shape.w * 0.012)).xy - 0.5;
            going += float2(curl.y, -curl.x) * abs(u.air.x) * 1.3 * step;

            float2 rise = u.box.xy - u.well.xy;
            float along = clamp(dot(at - u.well.xy, rise) / max(dot(rise, rise), 1.0), 0.0, 1.0);
            float aside = length(at - (u.well.xy + rise * along));
            going += normalize(rise + 1e-3) * u.dust.x * 900.0 * step * exp(-aside * aside / (2.0 * 52.0 * 52.0)) * (1.0 - along);

            if (u.finger.x > -9000.0) {
                float2 away = at - u.finger.xy;
                going += (u.finger.zw - going) * exp(-dot(away, away) / (2.0 * 30.0 * 30.0)) * (1.0 - exp(-step * 18.0));
            }
            for (int index = 0; index < 4; index++) {
                float4 ripple = u.ripples[index];
                if (ripple.w <= 0.0) continue;
                float2 away = at - ripple.xy;
                float reach = length(away), front = ripple.z * 560.0;
                float struck = exp(-(reach - front) * (reach - front) / (2.0 * 34.0 * 34.0)) * exp(-ripple.z * 3.2);
                going += away / max(reach, 1.0) * struck * ripple.w * 2600.0 * step;
            }
            now.write(float4(clamp(going, -1600.0, 1600.0), 0.0, 0.0), cell);
        }

        kernel void portal_spread(
            texture2d<float, access::read> going [[texture(0)]], texture2d<float, access::write> now [[texture(1)]],
            constant float& side [[buffer(0)]], uint2 cell [[thread_position_in_grid]])
        {
            uint2 last = uint2(going.get_width() - 1, going.get_height() - 1);
            if (any(cell > last)) return;
            float right = going.read(uint2(min(cell.x + 1, last.x), cell.y)).x;
            float left = going.read(uint2(cell.x > 0 ? cell.x - 1 : 0, cell.y)).x;
            float below = going.read(uint2(cell.x, min(cell.y + 1, last.y))).y;
            float above = going.read(uint2(cell.x, cell.y > 0 ? cell.y - 1 : 0)).y;
            now.write(float4((right - left + below - above) * 0.5 * side), cell);
        }

        kernel void portal_press(
            texture2d<float, access::read> was [[texture(0)]], texture2d<float, access::read> spread [[texture(1)]],
            texture2d<float, access::write> now [[texture(2)]], uint2 cell [[thread_position_in_grid]])
        {
            uint2 last = uint2(was.get_width() - 1, was.get_height() - 1);
            if (any(cell > last)) return;
            float around = was.read(uint2(min(cell.x + 1, last.x), cell.y)).x + was.read(uint2(cell.x > 0 ? cell.x - 1 : 0, cell.y)).x
                + was.read(uint2(cell.x, min(cell.y + 1, last.y))).x + was.read(uint2(cell.x, cell.y > 0 ? cell.y - 1 : 0)).x;
            now.write(float4((around - spread.read(cell).x) * 0.25), cell);
        }

        kernel void portal_even(
            texture2d<float, access::read> going [[texture(0)]], texture2d<float, access::read> press [[texture(1)]],
            texture2d<float, access::write> now [[texture(2)]], constant float& side [[buffer(0)]],
            uint2 cell [[thread_position_in_grid]])
        {
            uint2 last = uint2(going.get_width() - 1, going.get_height() - 1);
            if (any(cell > last)) return;
            float right = press.read(uint2(min(cell.x + 1, last.x), cell.y)).x;
            float left = press.read(uint2(cell.x > 0 ? cell.x - 1 : 0, cell.y)).x;
            float below = press.read(uint2(cell.x, min(cell.y + 1, last.y))).x;
            float above = press.read(uint2(cell.x, cell.y > 0 ? cell.y - 1 : 0)).x;
            float2 even = going.read(cell).xy - float2(right - left, below - above) * 0.5 / side;
            now.write(float4(even, 0.0, 0.0), cell);
        }

        /// The three inks and their heat, carried by the air and fed at the edge of the opening. Nothing comes in from
        /// beyond the screen: what lay at its edge would be drawn out into a band right across it.
        kernel void portal_ink(
            constant Portal& u [[buffer(0)]], texture2d<float> was [[texture(0)]],
            texture2d<float, access::write> now [[texture(1)]], texture2d<float> flow [[texture(2)]],
            texture2d<float> noise [[texture(3)]], uint2 cell [[thread_position_in_grid]])
        {
            if (any(cell >= uint2(now.get_width(), now.get_height()))) return;
            float2 size = float2(now.get_width(), now.get_height());
            float2 uv = (float2(cell) + 0.5) / size, at = uv * u.view.xy;
            float step = u.well.z;
            float2 going = flow.sample(near_edge, uv).xy;
            float2 from = uv - going * step / u.view.xy, past = max(max(-from, from - 1.0), 0.0) * u.view.xy;
            float4 ink = was.sample(near_edge, from) * exp(-max(past.x, past.y) / 2.0);
            ink *= exp(-step * float4(0.62, 0.62, 0.62, 2.2));

            float2 rel = at - u.box.xy, half_size = u.box.zw;
            float gap = outside(rel, half_size, u.shape.x);
            float angle = atan2(rel.y / max(half_size.y, 1.0), rel.x / max(half_size.x, 1.0)) / (2.0 * M_PI_F);
            float arms = u.temper.w;
            float4 grain = clouds(noise, float2(angle + u.shape.y, u.shape.w * 0.05 + u.well.w));
            float3 wave = 0.5 + 0.5 * cos(2.0 * M_PI_F * (angle * arms - u.shape.y * arms * 0.6 + float3(0.0, 0.333, 0.667))
                + (grain.xyz - 0.5) * 7.0);
            ink *= exp(-step * smoothstep(-6.0, -46.0, gap) * (2.6 * u.air.w + 1.2 * u.light.z));
            float ring = exp(-(gap - 3.0) * (gap - 3.0) / (2.0 * 9.0 * 9.0));
            float strength = u.air.z * (1.0 + 1.4 * u.light.w) + u.blow.x * 1.2;
            ink.xyz += ring * wave * wave * wave * strength * step * 5.2;
            ink.w += ring * strength * step * (0.6 + 3.0 * u.light.w + 5.0 * u.blow.x) * smoothstep(0.5, 0.9, grain.w);

            float2 rise = u.box.xy - u.well.xy;
            float along = clamp(dot(at - u.well.xy, rise) / max(dot(rise, rise), 1.0), 0.0, 1.0);
            float aside = length(at - (u.well.xy + rise * along));
            float wisp = exp(-aside * aside / (2.0 * 34.0 * 34.0)) * (1.0 - along) * smoothstep(0.0, 0.05, along);
            ink.xyz += wisp * u.dust.x * step * 2.2 * smoothstep(0.42, 0.75, clouds(noise, at / 300.0 + float2(0.0, u.shape.w * 0.5)).xyz);

            if (u.finger.x > -9000.0) {
                float2 away = at - u.finger.xy;
                float held = exp(-dot(away, away) / (2.0 * 17.0 * 17.0)) * min(length(u.finger.zw) / 260.0, 1.0);
                ink.xyz += held * step * 9.0 * (0.5 + 0.5 * cos(2.0 * M_PI_F * (u.shape.w * 0.4 + float3(0.0, 0.333, 0.667))));
            }
            now.write(min(ink, float4(1.7)), cell);
        }

        """

    private static let look = """
        struct Corner { float4 position [[position]]; };

        vertex Corner portal_corner(uint index [[vertex_id]]) {
            float2 at = float2((index << 1) & 2, index & 2);
            return { float4(at * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0) };
        }

        /// What is laid on a pixel: light where it is dark, ink where it is light, by the same densities.
        struct Laid {
            float3 light;
            float taken;
            void add(float3 ink, float density) { light += ink * density; taken += density; }
            void add(constant float4* inks, float3 densities) {
                add(inks[0].rgb, densities.x);
                add(inks[1].rgb, densities.y);
                add(inks[2].rgb, densities.z);
            }
        };

        /// Light on a dark ground, which grows brighter without growing white: a film gives each colour its own
        /// ceiling, and a strong light of any colour ends up as none.
        static float3 shone(float3 light) {
            float most = max(max(light.x, light.y), max(light.z, 1e-4));
            float3 kept = light / most * (1.0 - exp(-most * 1.15)), film = 1.0 - exp(-light * 1.15);
            return mix(kept, film, 0.3 + 0.5 * smoothstep(1.6, 4.5, most));
        }

        /// Four taps that read a coarse field as if it were smooth, where one shows its cells.
        static float4 smooth_field(texture2d<float> field, float2 uv) {
            float2 size = float2(field.get_width(), field.get_height());
            float2 at = uv * size - 0.5, base = floor(at), part = at - base;
            float2 w0 = (1.0 - part) * (1.0 - part) * (1.0 - part) / 6.0;
            float2 w1 = (4.0 - 6.0 * part * part + 3.0 * part * part * part) / 6.0;
            float2 w3 = part * part * part / 6.0, w2 = 1.0 - w0 - w1 - w3;
            float2 g0 = w0 + w1, g1 = w2 + w3;
            float2 h0 = (base - 0.5 + w1 / g0) / size, h1 = (base + 1.5 + w3 / g1) / size;
            return (field.sample(near_edge, float2(h0.x, h0.y)) * g0.x + field.sample(near_edge, float2(h1.x, h0.y)) * g1.x) * g0.y
                + (field.sample(near_edge, float2(h0.x, h1.y)) * g0.x + field.sample(near_edge, float2(h1.x, h1.y)) * g1.x) * g1.y;
        }

        /// What is seen down the opening, in the densities of the three inks.
        static float3 seen_down(constant Portal& u, texture2d<float> noise, float2 rel, float out, float angle) {
            float deep = -log(max(out, 0.02)), fallen = u.shape.z, turn = u.shape.y;
            float twist = u.wind.x * u.wind.y, arms = u.temper.w;
            int kind = int(u.temper.y + 0.5);
            float4 n;
            float3 seen;
            if (kind == 0) {
                n = clouds(noise, float2(angle * 2.0 - turn + deep * 0.07 * twist, deep * 0.34 - fallen * 0.55 + u.well.w));
                seen = smoothstep(0.46, 0.78, n.xyz);
            } else if (kind == 1) {
                n = clouds(noise, float2(angle - turn + deep * 0.1 * twist, deep * 0.22 - fallen * 0.4 + u.well.w));
                float3 wave = 0.5 + 0.5 * cos(2.0 * M_PI_F * (angle * arms - turn * arms + deep * twist * 0.42 + float3(0.0, 0.333, 0.667)) + (n.w - 0.5) * 5.0);
                seen = pow(wave, 3.0) * smoothstep(0.3, 0.7, n.xyz);
            } else if (kind == 2) {
                float2 at = turned(rel / max(max(u.box.z, u.box.w), 1.0), turn * 2.0) * 0.34;
                float4 warp = noise.sample(all_round, at + u.well.w + u.shape.w * 0.008);
                n = clouds(noise, at * 1.3 + (warp.xy - 0.5) * 0.55 + float2(0.0, fallen * 0.09));
                seen = smoothstep(0.44, 0.74, n.xyz);
            } else {
                float fold = abs(fract(angle * arms - turn * arms * 0.5) - 0.5);
                n = clouds(noise, float2(fold * 0.55 + deep * 0.05 * twist, deep * 0.36 - fallen * 0.5 + u.well.w));
                seen = smoothstep(0.45, 0.75, n.xyz) * (0.75 + 0.5 * fold);
            }
            return seen;
        }

        /// The edge of the opening, in its own character: how far off a pixel is from where it burns now, and
        /// how thick it is there.
        static float2 burning(constant Portal& u, texture2d<float> noise, float gap, float angle) {
            int kind = int(u.temper.x + 0.5);
            float turn = u.shape.y, time = u.shape.w, arms = u.temper.w, live = 0.5 + 0.6 * u.air.z + u.light.w;
            float4 n = clouds(noise, float2(angle * 2.0 - turn * 2.0, time * 0.11 + u.well.w));
            if (kind == 0) return float2(gap - (n.x - 0.42) * 22.0 * live, 1.6 + 3.0 * n.y);
            if (kind == 1) {
                float nearest = 1e3;
                for (int index = 0; index < 4; index++) {
                    float phase = float(index) * 1.7;
                    float swing = sin(2.0 * M_PI_F * (angle * (arms + float(index)) - turn * (2.0 + float(index) * 0.7)) + phase + time * 0.6);
                    nearest = min(nearest, abs(gap - swing * (3.0 + float(index) * 2.6) * live * (0.4 + n[index])));
                }
                return float2(nearest, 0.9);
            }
            if (kind == 2) {
                float petal = cos(2.0 * M_PI_F * (angle * arms * 2.0 - turn * arms));
                return float2(gap - petal * 5.0 * live - (n.x - 0.5) * 8.0, 1.5 + 1.6 * abs(petal));
            }
            if (kind == 3) {
                float4 fine = noise.sample(all_round, float2(angle * 7.0 + floor(time * 14.0) * 0.137, floor(time * 14.0) * 0.311));
                float jag = (n.x - 0.5) * 18.0 + (fine.x - 0.5) * 15.0 + (fine.y - 0.5) * 6.0;
                return float2(gap - jag * live, 0.8 + 2.4 * step(0.62, fine.z));
            }
            return float2(gap - (n.x - 0.5) * 7.0 * live, 2.4);
        }

        /// How far a film's colours have turned this far from where it burns: quickly at the edge, and hardly at
        /// all further out, where the glow would otherwise lie round the opening in rings.
        static float filmed(float far) { return far * 0.055 / (1.0 + abs(far) / 11.0); }

        /// How much of the light at a place on the ring counts as done, with both ends as soft as asked: what
        /// shines far has no line where the count begins.
        static float counted(float clock, float share, float soft) {
            if (share > 0.997) return 1.0;
            float over = 1.0 - smoothstep(share - soft, share + soft, clock);
            if (clock < 0.5) return over * smoothstep(-soft, soft, clock);
            return max(over, smoothstep(-soft, soft, clock - 1.0) * (1.0 - smoothstep(share - soft, share + soft, 0.0)));
        }

        /// When a place of the finished picture comes through, 0 first and 1 last.
        static float born(constant Portal& u, texture2d<float> noise, float2 rel, float out, float angle) {
            int kind = int(u.temper.z + 0.5);
            float4 n = clouds(noise, rel / 420.0 + u.well.w);
            float inner = min(out, 1.0);
            if (kind == 0) return inner * 0.86 + (n.x - 0.5) * 0.22 + 0.06;
            if (kind == 1) return clamp(inner * 0.45 + 0.5 * fract(angle * u.wind.y + inner * u.wind.x * 0.5) + (n.x - 0.5) * 0.12, 0.0, 1.0);
            if (kind == 2) return inner * (0.62 + 0.3 * cos(2.0 * M_PI_F * angle * u.temper.w)) + (n.x - 0.5) * 0.08 + 0.05;
            if (kind == 3) return clamp((n.x - 0.24) * 1.75, 0.0, 1.0) * 0.8 + inner * 0.18;
            float2 at = rel / 46.0, base = floor(at);
            float best = 9.0, lot = 0.0;
            for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
                float2 cell = base + float2(x, y), spot = cell + float2(hash(cell), hash(cell + 17.0));
                float far = length_squared(at - spot);
                if (far < best) { best = far; lot = hash(cell + 41.0); }
            }
            return clamp(lot * 0.5 + inner * 0.42, 0.0, 1.0);
        }

        fragment float4 portal_look(
            Corner in [[stage_in]], constant Portal& u [[buffer(0)]], texture2d<float> field [[texture(0)]],
            texture2d<float> flow [[texture(1)]], texture2d<float> noise [[texture(2)]],
            texture2d<float> sketch_was [[texture(3)]], texture2d<float> sketch_now [[texture(4)]],
            texture2d<float> picture [[texture(5)]], texture2d<float> behind_was [[texture(6)]],
            texture2d<float> behind_now [[texture(7)]])
        {
            float2 at = in.position.xy / u.view.z, uv = at / u.view.xy;
            bool dark = u.view.w > 0.5;
            float struck = 0.0;
            for (int index = 0; index < 4; index++) {
                float4 ripple = u.ripples[index];
                if (ripple.w <= 0.0) continue;
                float2 away = at - ripple.xy;
                float reach = length(away), front = ripple.z * 560.0, wide = 16.0 + ripple.z * 46.0;
                float ring = exp(-(reach - front) * (reach - front) / (2.0 * wide * wide)) * exp(-ripple.z * 2.6) * ripple.w;
                at -= away / max(reach, 1.0) * ring * 15.0;
                struck += ring;
            }
            float2 bent = at / u.view.xy;

            float3 color = u.ground.rgb;
            float2 middle = float2(0.5) + (bent - 0.5) * 0.82;
            float3 behind = mix(behind_was.sample(near_edge, middle).rgb, behind_now.sample(near_edge, middle).rgb, u.wind.z);
            color = mix(color, behind, u.light.y * u.pictures.z * (dark ? 0.46 : 0.42));

            float4 ink = smooth_field(field, bent);
            float2 going = flow.sample(near_edge, bent).xy;
            Laid laid = { float3(0.0), 0.0 };
            constant float4* inks = u.inks;
            float4 grain = noise.sample(all_round, at / 190.0 + going * 0.0006);
            float3 smoke = ink.xyz * (0.72 + 0.56 * grain.x);
            float cold = u.light.x;
            laid.add(inks, smoke * smoke * (dark ? 0.95 : 0.8) * (1.0 - cold));
            laid.add(u.ember.rgb, dot(smoke, smoke) * 0.6 * cold);
            laid.add(u.hot.rgb, ink.w * (dark ? 0.32 : 0.22));

            float2 rel = at - u.box.xy, half_size = u.box.zw;
            float gap = outside(rel, half_size, u.shape.x);
            float out = share_out(rel, half_size, u.shape.x);
            float angle = atan2(rel.y / max(half_size.y, 1.0), rel.x / max(half_size.x, 1.0)) / (2.0 * M_PI_F);
            float open = u.light.z, reveal = u.blow.y;
            float inside = smoothstep(0.7, -0.7, gap);

            if (inside > 0.0) {
                float quiet = mix(1.0, smoothstep(0.28, 1.05, out), u.air.w);
                float3 deep = dark ? u.ground.rgb * 0.3 + inks[0].rgb * 0.03 : mix(u.ground.rgb, float3(1.0), 0.72);
                color = mix(color, mix(color, deep, dark ? 0.94 : 0.9), inside * open);
                laid.light *= 1.0 - 0.75 * inside * open * (1.0 - smoothstep(0.55, 1.0, out));
                laid.taken *= 1.0 - 0.75 * inside * open * (1.0 - smoothstep(0.55, 1.0, out));
                float3 seen = seen_down(u, noise, rel, out, angle) * quiet;
                float lit = open * inside * (0.36 + 0.62 * smoothstep(0.2, 1.0, out)) * (0.65 + 0.6 * u.air.z + 0.9 * u.light.w);
                laid.add(inks, seen * lit * (dark ? 0.95 : 0.62) * (1.0 - 0.8 * cold));
                laid.add(u.ember.rgb, dot(seen, float3(0.33)) * lit * 0.7 * cold);
                laid.add(u.hot.rgb, inside * open * (1.0 - u.air.w) * exp(-out * 5.0) * 0.3 * u.air.z * (1.0 - u.show.y));

                if (u.show.y * u.blow.z > 0.001) {
                    float melt = u.show.x;
                    float4 torn = clouds(noise, rel / 330.0 + float2(u.shape.w * 0.02, -u.shape.w * 0.03) + u.well.w);
                    float2 pulled = turned(rel, melt * u.wind.y * u.wind.x * 0.42 * (1.15 - out)) + (torn.xy - 0.5) * 70.0 * melt - going * 0.05 * melt;
                    float2 place = clamp(pulled / (2.0 * half_size) + 0.5, 0.0, 1.0);
                    float3 drawn = mix(sketch_was.sample(near_edge, place).rgb, sketch_now.sample(near_edge, place).rgb, u.wind.w);
                    float come = smoothstep(0.0, 0.55, u.show.y * (1.62 - 0.5 * melt) - out * 0.34 * melt - (torn.z - 0.3) * 0.9 * melt - 0.12);
                    come *= inside * (1.0 - 0.35 * melt) * mix(1.0, smoothstep(1.0, 0.8, out), min(melt * 1.6, 1.0));
                    color = mix(color, drawn, come);
                    laid.light *= 1.0 - come * (0.9 - 0.3 * melt);
                    laid.taken *= 1.0 - come * (0.9 - 0.3 * melt);
                    laid.add(inks, seen * come * melt * (dark ? 0.22 : 0.16));
                }
            }

            float2 fire = burning(u, noise, gap, angle);
            float far = abs(fire.x);
            float clock = fract(atan2(rel.x / max(half_size.x, 1.0), -rel.y / max(half_size.y, 1.0)) / (2.0 * M_PI_F) + 1.0);
            float share = u.show.w;
            float3 told = mix(float3(1.0), mix(float3(0.3), float3(1.5), float3(
                counted(clock, share, 0.003), counted(clock, share, 0.03), share)), u.show.z);
            float head = u.show.z * exp(-abs(clock - share) * 60.0) * step(share, 0.997) * step(0.003, share);
            float edge = u.air.z * (1.0 - 0.42 * u.show.y * (1.0 - u.show.x));
            float line = exp(-far / fire.y), halo = exp(-far / 9.0), aura = exp(-max(gap, 0.0) / 44.0) * (gap > 0.0 ? 1.0 : exp(gap / 16.0));
            float3 hue = 0.5 + 0.5 * cos(2.0 * M_PI_F * (angle + u.shape.y * 0.7 + float3(0.0, 0.333, 0.667)));
            if (int(u.temper.x + 0.5) == 4) hue = 0.5 + 0.5 * cos(2.0 * M_PI_F * (filmed(fire.x) + angle * 2.0 + u.shape.y + float3(0.0, 0.333, 0.667)));
            hue = hue * hue + 0.08;
            float beat = 1.0 + 1.1 * u.light.w + 1.6 * u.blow.x;
            laid.add(inks, hue * (halo * told.y * 0.85 + aura * told.z * 0.3) * edge * beat * (dark ? 1.0 : 0.62) * (1.0 - cold));
            laid.add(u.ember.rgb, (halo * 0.7 + aura * 0.3) * edge * cold);
            laid.add(dark ? u.hot.rgb : float3(1.0), line * told.x * edge * beat * (dark ? 1.1 : 1.9) * (1.0 - 0.6 * cold));
            laid.add(u.hot.rgb, head * (halo * 1.6 + line * (dark ? 1.8 : 0.0)) * u.air.z);
            laid.add(u.hot.rgb, struck * (dark ? 0.2 : 0.1));

            float whole = 0.0;
            if (u.blow.w > 0.5 && reveal > 0.0 && inside > 0.0) {
                float when = born(u, noise, rel, out, angle), front = reveal * 1.12;
                float through = smoothstep(when - 0.001, when + 0.05, front) * inside;
                float2 place = rel / (2.0 * half_size) + 0.5;
                float push = (1.0 - reveal) * 0.05;
                float3 shown = picture.sample(picked, 0.5 + (place - 0.5) * (1.0 - push)).rgb;
                color = mix(color, shown, through);
                float burnt = exp(-abs(front - when - 0.03) * 22.0) * inside * (1.0 - reveal);
                laid.light *= 1.0 - through;
                laid.taken *= 1.0 - through;
                laid.add(u.hot.rgb, burnt * 1.5);
                laid.add(inks, hue * burnt * 0.9);
                whole = through;
            }

            color = dark ? 1.0 - (1.0 - color) * (1.0 - shone(laid.light))
                : mix(color, laid.light / max(laid.taken, 1e-4), 1.0 - exp(-laid.taken * 1.25));
            float white = u.blow.x * u.blow.x * (exp(-out * out * 1.1) * 0.75 + aura * 0.2) * (1.0 - 0.7 * whole);
            color = mix(color, dark ? mix(u.hot.rgb, float3(1.0), 0.6) : float3(1.0), clamp(white, 0.0, 0.92));
            color += (hash(in.position.xy + fract(u.shape.w) * 61.0) - 0.5) / 255.0;
            return float4(color, 1.0);
        }

        """

    private static let motes = """
        struct Mote {
            float2 at;
            float2 going;
            float life;
            float span;
            float size;
            float ink;
        };

        static float dice(thread uint& state) {
            state = state * 747796405u + 2891336453u;
            uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
            return float((word >> 22u) ^ word) / 4294967296.0;
        }

        /// Sets a mote out again where the portal wants one now, or puts it away for a moment.
        static Mote set_out(constant Portal& u, thread uint& state) {
            Mote mote;
            float each[4] = { u.dust.x * 1.2, u.dust.y * 0.8, u.dust.z * 0.34, u.dust.w * 9.0 };
            float all = max(each[0] + each[1] + each[2] + each[3], 1.0), chosen = dice(state) * all;
            float angle = dice(state) * 2.0 * M_PI_F;
            float2 way = float2(cos(angle), sin(angle)), half_size = u.box.zw;
            float corner = u.shape.x;
            float2 edge = way * min(half_size.x, half_size.y);
            float2 q = way / max(half_size - corner * 0.3, 1.0);
            float power = mix(8.0, 2.0, clamp(corner / max(min(half_size.x, half_size.y), 1.0), 0.0, 1.0));
            edge = way / pow(pow(abs(q.x), power) + pow(abs(q.y), power), 1.0 / power);
            float2 out = outward(edge, half_size), round = float2(-out.y, out.x) * sign(u.air.x + 1e-3);
            mote.size = 0.45 + pow(dice(state), 4.0) * 1.7;
            mote.ink = floor(dice(state) * 3.999);
            if (chosen < each[0]) {
                float aside = (dice(state) + dice(state) + dice(state) - 1.5) / 1.5;
                mote.at = u.well.xy + float2(aside * 170.0, (dice(state) - 0.7) * 110.0 * (1.0 - abs(aside)));
                mote.going = float2(-aside * 150.0, -140.0 - 260.0 * dice(state));
                mote.span = 0.7 + 1.2 * dice(state);
            } else if (chosen < each[0] + each[1]) {
                mote.at = u.box.xy + edge + out * (dice(state) * 16.0 - 4.0);
                mote.going = round * abs(u.air.x) * (0.8 + dice(state)) + out * (dice(state) - 0.35) * 60.0;
                mote.span = 0.5 + 1.1 * dice(state);
            } else if (chosen < each[0] + each[1] + each[2]) {
                mote.at = u.box.xy + edge * (1.05 + 0.75 * dice(state));
                mote.going = round * 12.0;
                mote.span = 2.0 + 3.0 * dice(state);
                mote.size *= 0.8;
            } else if (chosen < each[0] + each[1] + each[2] + each[3]) {
                mote.at = u.box.xy + edge;
                mote.going = (out + round * (dice(state) - 0.3) * 0.9) * (180.0 + 900.0 * dice(state) * dice(state));
                mote.span = 0.45 + 1.0 * dice(state);
                mote.size *= 1.25;
            } else {
                mote.at = float2(-100.0);
                mote.going = float2(0.0);
                mote.span = 0.05 + 0.25 * dice(state);
                mote.size = 0.0;
            }
            mote.life = mote.span;
            return mote;
        }

        kernel void portal_carry(
            constant Portal& u [[buffer(0)]], device Mote* motes [[buffer(1)]], texture2d<float> flow [[texture(0)]],
            uint index [[thread_position_in_grid]])
        {
            Mote mote = motes[index];
            float step = u.well.z;
            mote.life -= step;
            bool wanted = u.dust.w > 0.5 && mote.size == 0.0;
            if (mote.life <= 0.0 || wanted) {
                uint state = index * 1973u + uint(fract(u.shape.w * 0.0173) * 4294967040.0) + 9277u;
                dice(state);
                motes[index] = set_out(u, state);
                return;
            }
            float2 air = flow.sample(near_edge, mote.at / u.view.xy).xy;
            float2 rel = mote.at - u.box.xy, inward = -rel / max(length(rel), 1.0);
            mote.going += (air - mote.going) * (1.0 - exp(-step * 2.6));
            mote.going += (inward * 620.0 + float2(-inward.y, inward.x) * 260.0 * sign(u.air.x + 1e-3)) * u.dust.x * step;
            mote.at += mote.going * step;
            if (u.dust.x > 0.3 && share_out(rel, u.box.zw, u.shape.x) < 0.2) mote.life = min(mote.life, 0.08);
            motes[index] = mote;
        }

        struct Spark {
            float4 position [[position]];
            float2 across;
            float3 ink [[flat]];
            float strength [[flat]];
        };

        vertex Spark portal_mote(
            uint corner [[vertex_id]], uint index [[instance_id]], constant Portal& u [[buffer(0)]],
            const device Mote* motes [[buffer(1)]])
        {
            Mote mote = motes[index];
            Spark out;
            float speed = length(mote.going);
            float2 along = speed > 1.0 ? mote.going / speed : float2(1.0, 0.0), aside = float2(-along.y, along.x);
            float2 side = float2(corner & 1, corner >> 1) * 2.0 - 1.0;
            float size = mote.size * 2.4, reach = size + min(speed * 0.024, 34.0);
            float2 at = mote.at + along * side.x * reach + aside * side.y * size;
            float2 clip = at / u.view.xy * 2.0 - 1.0;
            out.position = mote.size > 0.0 ? float4(clip.x, -clip.y, 0.0, 1.0) : float4(-9.0, -9.0, 0.0, 1.0);
            out.across = side;
            int ink = int(mote.ink);
            out.ink = ink > 2 ? u.hot.rgb : u.inks[ink].rgb;
            out.ink = mix(out.ink, u.ember.rgb, u.light.x);
            float age = 1.0 - mote.life / max(mote.span, 0.01);
            float inside = 1.0 - smoothstep(-14.0, 0.0, outside(mote.at - u.box.xy, u.box.zw, u.shape.x));
            float covers = max(u.blow.y, 0.75 * u.show.y);
            out.strength = smoothstep(0.0, 0.22, age) * smoothstep(1.0, 0.55, age) * (1.0 - inside * covers) * (0.55 + 0.45 * u.air.z);
            return out;
        }

        fragment float4 portal_mote_look(Spark in [[stage_in]], constant Portal& u [[buffer(0)]]) {
            float far = dot(in.across, in.across);
            float dot_light = exp(-far * 4.5) * smoothstep(1.0, 0.7, far) * in.strength;
            if (u.view.w > 0.5) return float4(mix(in.ink, float3(1.0), 0.35) * dot_light * 0.95, 0.0);
            return float4(in.ink, 1.0) * dot_light * 0.8;
        }

        /// The renders that wait beside this one: beads going round it.
        vertex Spark portal_bead(uint corner [[vertex_id]], uint index [[instance_id]], constant Portal& u [[buffer(0)]]) {
            Spark out;
            float share = float(index) / max(u.ground.w, 1.0);
            float angle = 2.0 * M_PI_F * (share + u.shape.w * 0.045 * u.wind.y);
            float2 way = float2(cos(angle), sin(angle)), half_size = u.box.zw + 22.0;
            float round = clamp(u.shape.x / max(min(u.box.z, u.box.w), 1.0), 0.0, 1.0), power = mix(7.0, 2.0, round);
            float2 q = abs(way) / half_size;
            float2 at = u.box.xy + way / pow(pow(q.x, power) + pow(q.y, power), 1.0 / power);
            at += way * 2.5 * sin(u.shape.w * 1.7 + float(index) * 2.1);
            float2 side = float2(corner & 1, corner >> 1) * 2.0 - 1.0;
            float2 clip = (at + side * 11.0) / u.view.xy * 2.0 - 1.0;
            out.position = float4(clip.x, -clip.y, 0.0, 1.0);
            out.across = side;
            out.ink = u.inks[index % 3].rgb;
            out.strength = u.air.z;
            return out;
        }

        fragment float4 portal_bead_look(Spark in [[stage_in]], constant Portal& u [[buffer(0)]]) {
            float far = length(in.across);
            float body = smoothstep(0.36, 0.28, far), glow = exp(-far * far * 7.0) * smoothstep(1.0, 0.7, far);
            float shine = exp(-length_squared(in.across - float2(-0.1, -0.12)) * 60.0) * body;
            if (u.view.w > 0.5) return float4((in.ink * (body * 0.8 + glow * 0.75) + shine * 0.7) * in.strength, body * 0.5);
            float cover = max(body, glow * 0.4) * min(in.strength, 1.0);
            return float4(mix(in.ink, float3(1.0), shine * 0.8) * cover, cover);
        }

        """
}
