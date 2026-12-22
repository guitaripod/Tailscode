extension ColosseumShaders {
    /// The light every flame and spell throws, laid down small and read by everything, then what
    /// stands in it: the bowl behind, the islands, grass, leaves, the stones of a plan, the cloth of
    /// a banner and the fire itself.
    static let living = #"""
        FRAG(fs_lamp)
          float r = dot(v.uv, v.uv);
          float fall = saturate(1.0 - r);
          return float4(v.color.rgb * v.color.a * fall * fall / (1.0 + r * v.a.x), 0.0);
        END
        FRAG(fs_far)
          float2 at = v.px / u.screen.xy;
          float2 deep = (at - 0.5 + u.camera.xy / u.screen.xy) / v.a.x + 0.5;
          float3 c = SAMPLE(tex0, (deep - 0.5) * v.b.zw + 0.5).rgb;
          if (v.a.w > 0.0) { c = mix(c, SAMPLE(tex2, deep).rgb, v.a.w); }
          float3 lamp = SAMPLE(tex1, at).rgb;
          c = c * c;
          float room = 1.0 - saturate(luma(c));
          c = c * (1.0 + lamp * 3.4 * room * room * room) + lamp * 0.016;
          c *= 1.0 - v.a.y * smoothstep(v.a.z, 0.0, at.y);
          c *= 1.0 - v.b.x * smoothstep(1.0 - v.b.y, 1.0, at.y);
          return float4(sqrt(saturate(c)), 1.0);
        END
        FRAG(fs_near)
          float2 at = v.px / u.screen.xy;
          float2 baked = (v.px - v.b.xy - float2(0.0, (v.px.y - v.b.w) * v.b.z)) / u.screen.xy;
          float4 c = SAMPLE(tex0, baked);
          if (c.a < 0.004) { return float4(0.0); }
          float3 base = c.rgb / c.a;
          float4 relief = SAMPLE(tex2, baked);
          float reach = 10.0 * u.screen.z;
          float3 lamp = SAMPLE(tex1, at).rgb;
          float here = luma(lamp);
          float2 slope = float2(luma(SAMPLE(tex1, at + float2(reach / u.screen.x, 0.0)).rgb) - here, luma(SAMPLE(tex1, at + float2(0.0, reach / u.screen.y)).rgb) - here);
          float2 n = relief.xy * 2.0 - 1.0;
          float facing = saturate(0.62 + dot(n, slope / (length(slope) + 0.02)) * 0.75);
          float glass = relief.z;
          base = base * base;
          float3 tint = v.color.rgb;
          float edge = 1.0 - abs(relief.w - 0.5) * 2.0;
          float3 lit = base * (1.0 + lamp * facing * 5.0 * (1.0 - glass * 0.8));
          lit += glass * (tint * v.color.a * (0.055 * edge * edge + 0.012) + lamp * 0.006);
          lit += tint * v.color.a * pow(saturate(edge), 14.0) * 0.55;
          lit += tint * v.a.x * (0.10 * pow(saturate(edge), 3.0) + 0.02 * glass);
          return float4(sqrt(saturate(lit)) * c.a, c.a) * v.a.y;
        END
        FRAG(fs_glass)
          float3 c = SAMPLE(tex0, (v.px - v.b.xy) / u.screen.xy).rgb;
          float3 lamp = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          float3 lit = c * c * (1.0 + lamp * 0.62) + v.color.rgb * (v.color.a * 0.012 + v.a.x * 0.02) + lamp * 0.006;
          return float4(sqrt(saturate(lit)), 1.0);
        END
        FRAG(fs_grit)
          float2 at = floor((v.uv * 0.5 + 0.5) * 257.0);
          return float4(hash1(at - 256.0 * floor(at / 256.0)));
        END
        FRAG(fs_earth)
          float k = v.a.x;
          float2 px = (v.uv * 0.5 + 0.5) * v.b.xy + float2(0.0, v.b.z);
          float2 q = px / k;
          float x = v.uv.x;
          float roll = (noise(float2(q.x * 0.016, 3.0)) - 0.5) * 15.0 + (noise(float2(q.x * 0.07, 8.0)) - 0.5) * 5.0;
          float down = (px.y - u.screen.y + v.a.y + v.a.z * x * x * x * x) / k + roll;
          float cover = saturate(down + 0.5);
          if (cover <= 0.0) { return float4(0.0); }
          float bend = noise(q * 0.021 + 5.0);
          float3 stone = cells(q * float2(0.085, 0.125) + bend * 1.6);
          float round = smoothstep(0.52, 0.16, stone.x);
          float pebble = smoothstep(0.02, 0.20, round) * step(0.70, stone.z);
          float layer = noise(float2(q.x * 0.013 + 2.0, down * 0.12 + bend * 2.2));
          float grit = noise(q * 0.9);
          float3 c = mix(u.soil.rgb * 1.15, u.sand.rgb * 0.62, smoothstep(0.42, 0.68, layer)) * (0.68 + 0.5 * grit);
          c = mix(c, mix(u.stone.rgb, u.sand.rgb, 0.45) * (0.10 + 0.72 * stone.z) * (0.40 + 0.75 * round), pebble);
          float hang = 7.0 + 13.0 * noise(float2(q.x * 0.10, 2.0)) * noise(float2(q.x * 0.031, 6.0));
          float moss = smoothstep(hang + 5.0, hang - 4.0, down + 5.0 * (grit - 0.5));
          c = mix(c, mix(u.grass0.rgb, u.grass1.rgb * 0.85, noise(q * float2(0.55, 0.3))) * (0.6 + 0.5 * grit), moss);
          c *= (u.ambient.rgb * 1.5 + u.key.rgb * (0.16 + 0.62 * exp(-down * 0.13))) * (1.0 - 0.50 * smoothstep(6.0, 70.0, down));
          return float4(sqrt(saturate(c)) * cover, cover);
        END
        FRAG(fs_bank)
          float4 earth = SAMPLE(tex0, v.uv * 0.5 + 0.5);
          if (earth.a < 0.004) { return float4(0.0); }
          float3 c = earth.rgb / earth.a;
          float3 lamp = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          c *= c * (1.0 + lamp * (1.5 - 0.6 * v.uv.y) / (u.ambient.rgb * 1.5 + u.key.rgb * 0.36));
          return float4(show(c) * earth.a, earth.a);
        END
        float3 tinted(WITH float3 c, float which, float share) {
          float4 isle = u.isle[int(which + 0.5)];
          return mix(c, isle.rgb * (0.4 + 1.6 * luma(c)), isle.a * share);
        }
        FRAG(fs_blade)
          float t = v.uv.y;
          float half_width = v.size.x * (0.18 + 0.82 * pow(1.0 - t, 0.75));
          float cover = saturate(half_width - abs(v.uv.x) + 0.5);
          float3 low = mix(u.grass0.rgb, v.color.rgb * 0.35, v.color.a);
          float3 high = mix(mix(u.grass1.rgb, u.grass1.rgb * float3(1.35, 1.12, 0.6), v.m.y), v.color.rgb, v.color.a);
          float3 c = tinted(KIT mix(low * 0.55, high, t * t * 0.55 + t * 0.45), v.b.x, 1.0);
          float3 lamp = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          float rim = saturate(v.uv.x / max(half_width, 0.5)) * 0.35 * t;
          float3 light = u.ambient.rgb * 2.0 + u.key.rgb * (0.42 + 0.5 * t + rim) * (0.72 + 0.28 * v.m.w) + lamp * 2.3 * (0.4 + 0.6 * t);
          return float4(show(c * light) * cover, cover);
        END
        FRAG(fs_leaf)
          float x = v.uv.x;
          float y = v.uv.y;
          int kind = int(v.m.y + 0.5);
          float cover = 0.0;
          float3 c = v.color.rgb;
          float bright = 1.0;
          float glow = 0.0;
          float2 n = float2(x, y * 2.0 - 1.0);
          float r = length(n);
          if (kind == 0) {
            float wide = pow(saturate(sin(saturate(y) * 3.14159)), 0.75) * (1.15 - 0.45 * y);
            float off = (wide - abs(x)) * v.size.x * 0.5;
            cover = saturate(off + 0.5) * step(0.0, y) * step(y, 1.0);
            float rib = bell(x * v.size.x * 0.5, max(v.size.x * 0.035, 0.6));
            float vein = smoothstep(0.55, 0.95, sin((y * 9.0 - abs(x) * 2.2) * 3.0) * 0.5 + 0.5) * 0.12;
            c = mix(v.b.rgb, v.color.rgb, saturate(y * 0.9 + x * 0.32 + 0.1));
            bright = 0.86 + 0.28 * step(0.0, x) + rib * 0.35 - vein;
          } else if (kind == 1) {
            cover = saturate((1.0 - r) * v.size.x * 0.5 + 0.5);
            bright = 0.62 + 0.62 * saturate(dot(n, float2(-0.5, 0.75)) * 0.7 + 0.5) + 0.7 * bell(length(n - float2(-0.34, 0.42)), 0.2);
            c = mix(v.b.rgb, v.color.rgb, saturate(0.7 - n.x * 0.2 + n.y * 0.4));
          } else if (kind == 2) {
            float turn = atan2(n.x, n.y);
            float petals = 0.62 + 0.36 * pow(abs(cos(turn * 2.5)), 0.7);
            cover = saturate((petals - r) * v.size.x * 0.5 + 0.5);
            float eye = smoothstep(0.26, 0.2, r);
            c = mix(mix(v.color.rgb, v.color.rgb * 0.5, saturate(0.55 - r)), v.b.rgb, eye);
            bright = 0.8 + 0.5 * r + eye * 0.3;
          } else if (kind == 3) {
            float cap = y > 0.42 ? length(float2(x, (y - 0.42) / 0.58)) - 1.0 : max(abs(x) - 1.0, 0.36 - y);
            float under = max(abs(x) - 0.86, max(0.30 - y, y - 0.44));
            float stalk = max(abs(x + (y - 0.2) * 0.12) - 0.2 - 0.08 * (0.4 - y), max(y - 0.42, -y));
            float off = min(min(cap, under), stalk);
            cover = saturate(-off * v.size.x * 0.5 + 0.5);
            float spots = smoothstep(0.17, 0.12, length(float2(x + 0.38, y - 0.70) * float2(1.0, 0.8))) + smoothstep(0.13, 0.09, length(float2(x - 0.22, y - 0.82) * float2(1.0, 0.8))) + smoothstep(0.12, 0.08, length(float2(x - 0.6, y - 0.60) * float2(1.0, 0.8)));
            c = cap < 0.0 ? mix(v.color.rgb, v.b.rgb, saturate(spots)) : v.b.rgb * (under < 0.0 ? 0.55 : 0.85);
            bright = cap < 0.0 ? 0.7 + 0.6 * saturate(y) - x * 0.18 : 0.8;
            glow = under < 0.0 ? 0.18 : 0.0;
          } else if (kind == 4) {
            float wide = y < 0.72 ? 0.55 + 0.45 * y / 0.72 : (1.0 - y) / 0.28;
            float off = (wide - abs(x)) * v.size.x * 0.5;
            cover = saturate(off + 0.5) * step(0.0, y);
            float facet = x < -0.18 ? 1.25 : (x < 0.35 ? 0.85 : 0.5);
            float edge = bell((x + 0.18) * v.size.x * 0.5, 0.8) + bell((x - 0.35) * v.size.x * 0.5, 0.8);
            c = mix(v.b.rgb, v.color.rgb, saturate(y));
            bright = facet + edge * 0.7;
            glow = 0.22 + 0.14 * y;
          } else {
            cover = saturate((1.0 - r) * v.size.x * 0.5 + 0.5);
            c = mix(v.color.rgb, v.b.rgb, 0.7 * bell(r, 0.45));
            glow = 0.55;
          }
          c = tinted(KIT c, v.a.w, 0.8);
          cover *= v.color.a;
          float3 lamp = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          float3 light = u.ambient.rgb * 2.0 + u.key.rgb * 0.82 * bright + lamp * 2.4;
          return float4(show(c * light + c * glow) * cover, cover);
        END
        FRAG(fs_block)
          float2 d = v.uv * v.size * 0.5;
          float narrow = mix(1.0, v.a.w, v.uv.y * -0.5 + 0.5);
          float2 half_size = v.size * 0.5 * float2(narrow, 1.0) - 1.0;
          float k = v.b.x;
          float off = box(d, half_size, 2.4 * k);
          float cover = saturate(0.5 - off);
          float rough = wisp(tex2, v.px / k * 0.16 + v.a.z * 7.0);
          float h = smoothstep(0.0, -4.0 * k, off);
          float2 n = d / max(half_size, float2(1.0));
          float edge = 1.0 - h;
          float diff = saturate(0.58 - n.x * edge * 0.55 - n.y * edge * 0.6 + (rough - 0.5) * 0.45);
          float3 lamp = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          float3 c = u.stone.rgb * (0.36 + 0.50 * rough) * (u.ambient.rgb * 1.5 + u.key.rgb * diff * 0.9 + lamp * 1.5);
          float bar = box(d, float2(half_size.x * 0.52, max(1.1 * k, 1.0)), k);
          float dots = box(float2(abs(d.x) - half_size.x * 0.72, d.y), float2(max(k, 1.0)), k);
          float rune = min(bar, dots);
          float lit = v.a.x;
          float pulse = 0.72 + 0.28 * sin(u.screen.w * 3.4) * v.a.y;
          float carve = smoothstep(1.2, -0.6, rune);
          c *= 1.0 - 0.6 * carve * (1.0 - lit);
          c = mix(c, v.color.rgb * pulse * 1.15, carve * lit);
          c += v.color.rgb * lit * pulse * 0.16 * bell(max(rune, 0.0), 3.0 * k);
          float ghost = v.color.a;
          float hollow = smoothstep(1.3 * k, 0.0, abs(off + 0.8 * k)) * (1.0 - ghost) * 0.80;
          float alpha = cover * ghost;
          return float4(show(c) * alpha + show(v.color.rgb * 0.5) * hollow * cover, alpha + hollow * cover * 0.6);
        END
        FRAG(fs_cloth)
          float x = v.uv.x;
          float t = v.uv.y;
          float tail = 1.0 - 0.16 * (1.0 - abs(x));
          float cover = saturate((tail - t) * v.size.y * 0.8 + 0.5) * saturate((1.0 - abs(x)) * v.size.x * 0.5 + 0.5);
          float phase = t * 5.4 - u.screen.w * 3.1 + v.m.z;
          float fold = cos(phase) * 0.30 + sin(x * 7.0 + t * 3.0) * 0.07;
          float hem = 1.0 - smoothstep(0.80, 0.86, abs(x)) * smoothstep(1.0, 0.94, abs(x));
          float3 c = v.color.rgb * (0.36 + 0.10 * grain(tex2, v.px * 0.5));
          float3 gold = float3(0.86, 0.60, 0.22);
          float trim = max(1.0 - hem, smoothstep(0.075, 0.055, t) * smoothstep(0.015, 0.03, t));
          trim = max(trim, smoothstep(0.045, 0.025, abs(tail - t - 0.05)));
          c = mix(c, gold * 0.75, saturate(trim));
          float2 mark = float2(x * 0.5 / 0.62, (t - 0.36) * v.size.y / v.size.x / 0.62);
          float2 inside = step(abs(mark), float2(0.5));
          float ink = SAMPLE(tex0, v.a.xy + (mark + 0.5) * v.a.zw).a * inside.x * inside.y;
          c = mix(c, float3(0.98, 0.93, 0.82), ink * 0.94);
          float slot = (x * 0.5 + 0.5) * 7.0 - 1.0;
          float pip = smoothstep(0.42, 0.34, abs(fract(slot) - 0.5)) * step(0.0, slot) * step(slot, 5.0) * smoothstep(0.028, 0.02, abs(t - 0.725)) * step(0.0, v.b.x);
          float on = step(floor(slot) + 0.5, v.b.x);
          float3 heat = v.b.y > 0.5 ? rainbow(slot / 5.0 - u.screen.w * 0.12) : float3(1.0, 0.72, 0.22);
          c = mix(c, mix(float3(0.02), heat, on), pip);
          float3 lamp = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          float3 light = u.ambient.rgb * 2.0 + u.key.rgb * (0.85 + fold) + lamp * 2.6;
          light = mix(light, float3(1.0), pip * on * 0.85);
          return float4(show(c * light) * cover, cover);
        END
        FRAG(fs_flame)
          float x = v.uv.x;
          float y = 0.5 - v.uv.y * 0.5;
          float t = u.screen.w * v.a.y + v.m.z * 19.0;
          float wide = (1.0 - y) * (0.32 + 0.38 * smoothstep(0.0, 0.18, y)) + 0.04;
          if (abs(x) > wide + 0.54 * (0.25 + y)) { return float4(0.0); }
          float2 q = float2(x * 1.6, y * 2.3 - t * 1.7);
          float swirl = wisp(tex2, q * 1.5 + v.m.z * 3.0) - 0.47;
          float lick = grain(tex2, float2(x * 3.4 + swirl * 1.6, y * 2.0 - t * 2.6));
          float bend = swirl * (0.25 + y);
          float body = 1.0 - abs(x + bend) / max(wide, 0.01);
          body = saturate(body * 1.25) - y * y * (0.34 + lick * 0.95);
          body *= smoothstep(0.0, 0.05, y);
          float heat = saturate(body * 1.7);
          float3 c = mix(v.color.rgb, v.b.rgb, smoothstep(0.25, 0.62, heat));
          c = mix(c, float3(1.0, 0.97, 0.86), smoothstep(0.66, 1.0, heat) * 0.8);
          float a = smoothstep(0.02, 0.32, heat) * v.color.a;
          return float4(c * a * v.a.x, a * 0.35);
        END

        """#
}
