extension ColosseumShaders {
    /// What the fight throws about: light added over everything, smoke, the crystal a waiting agent
    /// stands in, shadows, and the weather over an island.
    static let magic = #"""
        FRAG(fs_fx)
          int kind = int(v.m.y + 0.5);
          float t = v.m.w;
          float seed = v.m.z;
          float time = u.screen.w;
          float2 p = v.uv;
          float r = length(p);
          float a = 0.0;
          float hot = 0.0;
          if (kind == 0) {
            float fall = saturate(1.0 - r);
            a = fall * fall * (0.35 + 0.65 * fall);
          } else if (kind == 1) {
            a = saturate((1.0 - r) * v.size.x * 0.5 / 1.2);
            hot = 0.5 * bell(r, 0.6);
          } else if (kind == 2) {
            float w = max(v.a.x, 2.0 / v.size.x);
            float off = abs(r - (0.92 - w));
            a = bell(off, w) + 0.30 * bell(off, w * 4.5) * step(r, 1.0);
            a *= smoothstep(1.0, 0.94, r);
            hot = 0.7 * bell(off, w * 0.5);
          } else if (kind == 3) {
            float head = 1.0 - saturate(abs(p.x - 0.55) / 0.45);
            float tail = saturate((p.x + 1.0) / 1.55) * step(p.x, 0.55) + head * step(0.55, p.x);
            float w = 0.06 + 0.42 * tail;
            a = tail * tail * bell(p.y, w * 0.8);
            hot = a * bell(p.y, w * 0.32) * tail;
          } else if (kind == 4) {
            float turn = atan2(p.y, p.x);
            float along = (turn + 1.45) / 2.90;
            float head = t * 1.9;
            float tail = head - 0.95;
            float lit = smoothstep(tail, min(head, 1.0), along) * step(along, head) * step(0.0, along) * step(along, 1.0);
            float point = sqrt(saturate((head - along) * 3.4));
            float thick = 0.34 * pow(saturate(sin(saturate(along) * 3.14159)), 0.8) * (1.0 - 0.45 * saturate(t)) * point + 0.002;
            float deep = 0.95 - r;
            float body = smoothstep(-0.012, 0.012, deep) * smoothstep(thick, thick * 0.30, deep) * smoothstep(0.0, 0.06, point);
            float fade = 1.0 - smoothstep(0.62, 1.0, t);
            float pits = 0.75 + 0.45 * grain(tex2, float2(along * 26.0, r * 14.0 + seed));
            a = (body * lit * pits * 1.15 + 0.35 * bell(deep, 0.10) * lit * point) * fade;
            hot = smoothstep(-0.01, 0.012, deep) * smoothstep(0.075, 0.018, deep) * lit * fade * 1.1 * point;
          } else if (kind == 5) {
            float along = p.x * 0.5 + 0.5;
            float px = v.size.x;
            float wave = wisp(tex2, float2(along * px / v.size.y * 0.8 - time * 6.0, seed)) - 0.47;
            float y = p.y + wave * 0.5 * smoothstep(0.0, 0.12, along);
            float core = bell(y, 0.13 + 0.03 * sin(time * 31.0 + along * 20.0));
            float sheath = bell(y, 0.42);
            float flow = 0.62 + 0.38 * sin(along * px / v.size.y * 2.6 - time * 24.0);
            float ends = smoothstep(0.0, 0.03, along) * smoothstep(v.a.x, v.a.x - 0.05, along);
            a = (sheath * 0.55 * flow + core) * ends;
            hot = core * ends * 0.9;
          } else if (kind == 6) {
            float rim = smoothstep(0.62, 0.97, r) * smoothstep(1.0, 0.965, r);
            float2 g = p * 6.5;
            float2 hx = float2(g.x * 1.1547, g.y + g.x * 0.57735);
            float2 f = fract(hx) - 0.5;
            float hex = smoothstep(0.40, 0.49, max(abs(f.x), max(abs(f.y), abs(f.x + f.y))));
            float2 toward = float2(cos(v.a.x), sin(v.a.x));
            float side = saturate(dot(p, toward) * 0.85 + 0.35);
            float wave = bell(length(p - toward * 0.86) - t * 1.7, 0.16);
            float up = smoothstep(1.0, 0.55, p.y);
            a = (rim * 0.75 + hex * 0.22 * smoothstep(1.0, 0.9, r) * (0.10 + wave * 1.9)) * (0.05 + side * side) * (1.0 - t) * up;
            hot = wave * rim * (1.0 - t) * side * up * 0.7;
          } else if (kind == 7) {
            float turn = atan2(p.y, p.x) + time * 0.7;
            float w = 3.2 / v.size.x;
            float rings = bell(r - 0.93, w) + bell(r - 0.80, w) + bell(r - 0.42, w);
            float cell = turn * 12.0 / 6.28318;
            float rune = step(r, 0.90) * step(0.83, r) * step(0.5, hash1(float2(floor(cell * 4.0), floor(r * 40.0) + seed)));
            float back = -turn * 1.7;
            float tri = cos(floor(0.5 + back / 2.0944) * 2.0944 - back) * r;
            float tri2 = cos(floor(0.5 + (back + 1.0472) / 2.0944) * 2.0944 - back - 1.0472) * r;
            float star = (bell(tri - 0.40, w) + bell(tri2 - 0.40, w)) * step(r, 0.81);
            a = rings + rune * 0.75 + star * 0.9 + 0.16 * smoothstep(1.0, 0.0, r);
            a *= smoothstep(1.0, 0.97, r) * smoothstep(0.0, 0.25, t + r * 0.0) * step(r, t * 1.6 + 0.02);
            hot = (rings + star) * 0.14 * step(r, t * 1.6);
          } else if (kind == 8) {
            float along = p.x * 0.5 + 0.5;
            float px = v.size.x / v.size.y;
            float beat = floor(time * 18.0) + seed;
            float jag = (grain(tex2, float2(along * px * 2.1, beat)) - 0.5) * 1.1 + (grain(tex2, float2(along * px * 5.6, beat + 9.0)) - 0.5) * 0.5;
            float y = p.y - jag * smoothstep(0.0, 0.12, along) * smoothstep(1.0, 0.88, along);
            a = bell(y, 0.07) + 0.38 * bell(y, 0.26);
            a *= smoothstep(0.0, 0.02, along) * smoothstep(1.0, 0.98, along);
            hot = bell(y, 0.05);
          } else if (kind == 9) {
            float along = p.x * 0.5 + 0.5;
            float wide = along * 0.90 + 0.04;
            float y = p.y / wide;
            float cone = smoothstep(1.0, 0.90, abs(y)) * (1.0 - along * 0.55);
            float rays = 0.65 + 0.35 * grain(tex2, float2(y * 6.0, time * 0.8));
            float line = bell(fract(along * 1.6 - time * 1.1) - 0.5, 0.045);
            float cell = floor(along * 13.0 - time * 3.0);
            float glyphs = step(0.52, hash1(float2(cell, floor(y * 7.0) + seed))) * step(abs(fract(along * 13.0 - time * 3.0) - 0.5), 0.30) * step(abs(fract(y * 7.0) - 0.5), 0.26);
            float brim = bell(abs(y) - 0.93, 0.05);
            a = cone * (0.26 * rays + line * 0.8 + glyphs * 0.42) * smoothstep(0.0, 0.10, along) + brim * 0.5 * (1.0 - along);
            a *= smoothstep(1.0, 0.82, along);
            hot = line * cone * 0.4;
          } else if (kind == 10) {
            float star = max(0.0, 1.0 - abs(p.x)) * bell(p.y, 0.05) + max(0.0, 1.0 - abs(p.y)) * bell(p.x, 0.05);
            a = star + 0.7 * bell(r, 0.16);
            hot = bell(r, 0.12) + star * 0.6;
          } else if (kind == 11) {
            float y = p.y * 0.5 + 0.5;
            float drift = grain(tex2, float2(p.x * 5.0 + seed, y * 2.0 + time * 1.6));
            float shaft = bell(p.x, 0.30) * 0.8 + bell(p.x, 0.07) * 0.9;
            a = shaft * (0.55 + 0.6 * drift) * smoothstep(0.0, 0.35, y) * smoothstep(1.0, 0.94, y);
            hot = bell(p.x, 0.045) * smoothstep(0.1, 0.8, y) * 0.7 * smoothstep(1.0, 0.94, y);
          } else if (kind == 13) {
            float turn = atan2(p.y, p.x);
            float swirl = wisp(tex2, float2(turn * 1.9 + r * 5.0 - time * 2.4, r * 3.0 - time * 0.8));
            float rim = bell(r - 0.84, 0.06) + 0.45 * bell(r - 0.84, 0.17);
            float well = smoothstep(0.84, 0.2, r) * swirl * swirl * 1.2;
            a = (rim * (0.7 + 0.6 * swirl) + well) * smoothstep(1.0, 0.95, r);
            hot = bell(r - 0.84, 0.03) * 0.7;
          } else if (kind == 14) {
            float x = p.x * 0.5 + 0.5;
            float body = length(float2((p.x - 0.80) * v.size.x / v.size.y, p.y)) ;
            float ball = bell(body, 0.34);
            float wide = 0.10 + 0.62 * x;
            float lick = wisp(tex2, float2(x * 5.0 - time * 5.0, p.y * 2.6 + seed));
            float tail = bell(p.y, wide * 0.55) * x * x * smoothstep(0.98, 0.86, x) * (0.4 + 1.1 * lick);
            a = ball + tail;
            hot = bell(body, 0.19) + tail * 0.25;
          }
          a *= v.color.a;
          hot *= v.color.a;
          return float4(v.color.rgb * a + float3(1.0) * hot * 0.75, 0.0);
        END
        FRAG(fs_puff)
          float r = length(v.uv);
          float n = cloud(tex2, v.uv * 1.9 + v.m.z * 11.0 + float2(0.0, u.screen.w * 0.25));
          float body = saturate((1.0 - r) * 1.5 + (n - 0.62) * 1.7);
          float a = smoothstep(0.0, 0.55, body) * v.color.a;
          float top = saturate(0.55 - v.uv.y * 0.55 - v.uv.x * 0.25 + (n - 0.5));
          float3 lamp = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          float3 c = v.color.rgb * (0.35 + 0.75 * top) * (0.45 + 0.75 * luma(u.key.rgb) + lamp * 2.4);
          return float4(show(c) * a, a);
        END
        FRAG(fs_crystal)
          float x = v.uv.x;
          float y = 0.5 - v.uv.y * 0.5;
          float seed = v.m.z;
          float shoulder = 0.68 + 0.05 * sin(seed * 9.0);
          float wide = y < shoulder ? mix(0.70, 0.94, pow(y / shoulder, 0.7)) : 0.94 * (1.0 - y) / (1.0 - shoulder);
          wide = max(wide, 0.0);
          float px = 2.0 / v.size.x;
          float off = abs(x) - wide;
          float cover = saturate(0.5 - off / px) * smoothstep(0.0, 0.03, y);
          float left = -0.36 * wide + 0.04 * sin(seed * 5.0);
          float right = 0.44 * wide;
          float apex = saturate((y - shoulder) / (1.0 - shoulder));
          left = mix(left, 0.10 * wide, apex);
          right = mix(right, 0.10 * wide, apex);
          float facet = x < left ? 0.72 : (x < right ? 0.34 : 0.50);
          facet += (y > shoulder ? 0.22 : 0.0) * (x < right ? 1.0 : 0.4);
          float line = 1.6 * v.a.x * px;
          float ridge = bell(x - left, line) + bell(x - right, line) + 0.8 * bell(y - shoulder, line * 0.7) * step(abs(x), wide);
          float border = bell(off + line * 0.6, line * 1.1);
          float glint = bell(x * 0.7 + y * 1.4 - fract(u.screen.w * 0.17 + seed) * 4.4 + 0.9, 0.10);
          float3 web = cells(float2(x * 2.6, y * 4.6) + seed);
          float split = smoothstep(0.06, 0.0, web.y - web.x) * v.a.y;
          float pulse = 0.82 + 0.18 * sin(u.screen.w * v.a.z);
          float3 c = v.color.rgb;
          float body = (0.13 + 0.26 * facet) * cover * (0.75 + 0.5 * y);
          float light = (ridge * 0.42 + border * 0.95 + glint * (0.30 + 0.4 * facet) + split * 1.2) * cover;
          return float4((c * c * body * 0.95 * pulse + mix(c, float3(1.0), 0.50) * light * pulse) * v.color.a, body * 0.9 * v.color.a);
        END
        FRAG(fs_shade)
          float r = dot(v.uv, v.uv);
          float a = saturate(1.0 - r);
          a = a * a * v.color.a;
          return float4(v.color.rgb * a, a);
        END
        FRAG(fs_veil)
          int kind = int(v.m.y + 0.5);
          float2 g = v.uv * 0.5 + 0.5;
          float a = v.color.a;
          if (kind == 1) {
            a *= smoothstep(1.0, 0.0, g.y);
          } else if (kind == 2) {
            float drift = cloud(tex2, float2(g.x * v.size.x / v.size.y * 1.6 + u.screen.w * 0.07 + v.m.z, g.y * 1.7 - u.screen.w * 0.02));
            a *= smoothstep(0.28, 0.72, drift + 0.30 * g.y) * smoothstep(0.0, 0.25, g.y) * smoothstep(1.0, 0.80, g.y) * smoothstep(1.0, 0.86, abs(v.uv.x));
          } else if (kind == 3) {
            a *= smoothstep(0.0, 1.0, g.y);
          } else if (kind == 4) {
            float2 inward = (v.uv * v.a.xy * 0.5 + 0.5) * v.size;
            a *= saturate(length(v.size - inward) - v.size.x + 0.5);
          }
          return float4(v.color.rgb * a, a);
        END

        """#

    /// What is read rather than watched: bars and pills, words from the scribe's sheet, the mark a
    /// state wears beside its word, and the glass globe the whole world is entered and left through.
    static let print = #"""
        FRAG(fs_plate)
          float2 d = v.uv * v.size * 0.5;
          float2 half_size = v.size * 0.5 - v.a.y - 0.5;
          float off = box(d, half_size, min(v.a.x, min(half_size.x, half_size.y)));
          float cover = saturate(0.5 - off);
          float along = saturate((d.x + half_size.x) / (2.0 * half_size.x));
          float full = saturate((v.a.z - along) * v.size.x + 0.5);
          float gleam = 0.84 + 0.30 * saturate(0.5 - d.y / max(half_size.y, 0.5) * 0.5) * v.m.w;
          float3 c = v.color.rgb * v.color.a * gleam * full;
          float a = v.color.a * full;
          c += v.b.rgb * v.b.a * (1.0 - full);
          a += v.b.a * (1.0 - full);
          float line = saturate(1.0 - abs(off + v.a.w * 0.5) / max(v.a.w * 0.5, 0.5)) * v.m.z;
          float3 inked = mix(c * cover, v.color.rgb, line);
          float whole = mix(a * cover, 1.0, line);
          float halo = v.a.y > 0.0 ? bell(max(off, 0.0), v.a.y * 0.5) * 0.45 : 0.0;
          return float4(inked + v.color.rgb * v.color.a * halo * (1.0 - cover), whole);
        END
        FRAG(fs_word)
          float2 at = v.a.xy + (v.uv * 0.5 + 0.5) * v.a.zw;
          return SAMPLE(tex0, at) * float4(v.color.rgb * v.color.a, v.color.a);
        END
        FRAG(fs_glyph)
          int kind = int(v.m.y + 0.5);
          float2 p = v.uv;
          float r = length(p);
          float px = 2.0 / v.size.x;
          float t = u.screen.w * v.a.x;
          float off = 1.0;
          float fade = 1.0;
          if (kind == 0) {
            float turn = atan2(p.y, p.x) / 6.28318 + 0.5;
            float along = fract(turn - t * 0.9);
            off = abs(r - 0.68) - 0.13;
            fade = 0.16 + 0.84 * along * along;
          } else if (kind == 1) {
            float2 q = float2(wrap(p.x + 1.0, 0.6667) - 0.3333, p.y + 0.16 * sin(t * 5.0 - floor((p.x + 1.0) / 0.6667) * 1.1));
            off = length(q) - 0.21;
            fade = 0.45 + 0.55 * saturate(0.5 + 0.7 * sin(t * 5.0 - floor((p.x + 1.0) / 0.6667) * 1.1));
          } else if (kind == 2) {
            off = min(box(p - float2(0.0, -0.22), float2(0.15 - 0.05 * p.y, 0.52), 0.12), length(p - float2(0.0, 0.68)) - 0.17);
          } else if (kind == 3) {
            float turn = atan2(p.y, p.x) + t * 3.0;
            float a1 = wrap(turn, 3.14159);
            off = max(abs(r - 0.62) - 0.11, 0.55 - a1);
            float2 q = float2(cos(-t * 3.0) * p.x - sin(-t * 3.0) * p.y, 0.0);
            q = float2(p.x * cos(t * 3.0) - p.y * sin(t * 3.0), p.x * sin(t * 3.0) + p.y * cos(t * 3.0));
            float2 tip = abs(q.x) * float2(1.0, 0.0) + float2(-0.62, q.y * sign(q.x) - 0.12);
            off = min(off, max(abs(tip.x) + tip.y * 0.9 - 0.30, -tip.y));
          } else if (kind == 4) {
            off = max(length(p - float2(-0.08, 0.0)) - 0.72, 0.62 - length(p - float2(0.30, -0.22)));
          } else if (kind == 5) {
            off = min(segment(p, float2(-0.60, 0.05), float2(-0.16, 0.48)), segment(p, float2(-0.16, 0.48), float2(0.64, -0.46))) - 0.13;
          } else if (kind == 6) {
            off = min(segment(p, float2(-0.5, -0.5), float2(0.5, 0.5)), segment(p, float2(-0.5, 0.5), float2(0.5, -0.5))) - 0.14;
          } else if (kind == 7) {
            off = box(p, float2(0.5), 0.12);
          } else if (kind == 8) {
            off = min(abs(r - 0.62) - 0.10, segment(p, float2(-0.62, 0.62), float2(0.62, -0.62)) - 0.10);
          } else if (kind == 9) {
            float turn = atan2(p.y, p.x) + t * 1.4;
            off = max(r - 0.62 - 0.16 * smoothstep(-0.3, 0.3, cos(turn * 7.0)), 0.26 - r);
          } else if (kind == 11) {
            off = min(segment(p, float2(-0.62, -0.62), float2(0.62, 0.62)), segment(p, float2(-0.62, 0.62), float2(0.62, -0.62))) - 0.115;
          } else if (kind == 12) {
            off = min(length(p) - 0.17, length(float2(abs(p.x) - 0.72, p.y)) - 0.17);
          } else if (kind == 13) {
            p.y = -p.y;
            float2 q = float2(abs(p.x), p.y);
            float blade = segment(p, float2(-0.50, -0.42), float2(0.78, 0.80)) - 0.085;
            float other = segment(p, float2(0.50, -0.42), float2(-0.78, 0.80)) - 0.085;
            off = min(max(blade, 0.075 - segment(p, float2(0.50, -0.42), float2(-0.78, 0.80))), other);
            off = min(off, segment(q, float2(0.22, -0.52), float2(0.66, -0.12)) - 0.075);
            off = min(off, segment(q, float2(0.50, -0.42), float2(0.78, -0.72)) - 0.095);
          } else if (kind == 14) {
            p.y = -p.y;
            float2 q = float2(abs(p.x), p.y);
            off = box(p - float2(0.0, -0.66), float2(0.84, 0.10), 0.05);
            off = min(off, box(p - float2(0.0, 0.62), float2(0.84, 0.10), 0.05));
            float arch = max(abs(length(float2(q.x - 0.40, max(q.y - 0.02, 0.0))) - 0.31) - 0.075, -q.y - 0.60);
            off = min(off, arch);
          } else if (kind == 15 || kind == 16) {
            float2 q = p + float2(0.30, 0.0);
            off = box(q - float2(-0.34, 0.0), float2(0.22, 0.24), 0.06);
            off = min(off, max(max(abs(q.y) - 0.20 - (q.x + 0.30) * 0.86, q.x - 0.16), -q.x - 0.40));
            if (kind == 15) {
              float2 w = q - float2(0.10, 0.0);
              float open = abs(w.y) - w.x * 1.05;
              off = min(off, max(min(abs(length(w) - 0.42), abs(length(w) - 0.76)) - 0.075, open));
            } else {
              off = min(off, min(segment(p, float2(0.26, -0.28), float2(0.82, 0.28)), segment(p, float2(0.26, 0.28), float2(0.82, -0.28))) - 0.085);
            }
          } else if (kind == 17) {
            float2 q = float2(abs(p.x), p.y);
            off = length((p - float2(0.0, 0.34)) * float2(1.0, 1.28)) - 0.42;
            off = max(off, 0.20 - length(float2(q.x, p.y - 0.94)));
            off = min(off, length((q - float2(0.26, -0.52)) * float2(1.25, 0.86)) - 0.21);
            off = min(off, length((q - float2(0.70, -0.14)) * float2(1.20, 0.88)) - 0.20);
          } else {
            off = r - 0.42;
          }
          float a = saturate(0.5 - off / px) * fade * v.color.a;
          return float4(v.color.rgb * a, a);
        END
        FRAG(fs_globe)
          float2 d = v.px - u.iris.xy;
          float R = max(u.iris.z, 1.0);
          float r = length(d) / R;
          float glass = u.iris.w;
          float halo = 0.0;
          float3 tint = mix(u.accent.rgb, float3(0.75, 0.88, 1.0), 0.55);
          if (r > 1.0) {
            halo = bell((r - 1.0) * R, 26.0 * u.screen.z) * 0.30 * glass * v.a.y;
            float under = 0.40 * glass * v.a.y * bell(length((d - float2(0.0, 0.10 * R)) / R) - 0.94, 0.16);
            return float4(tint * halo, under * (1.0 - halo)) * v.color.a;
          }
          float cover = saturate((1.0 - r) * R + 0.5);
          float curve = asin(min(r, 0.999)) / 1.5708;
          float swell = mix(1.0, curve / max(r, 0.02), 0.85);
          float reach = 0.56 * max(u.screen.x * 0.80, u.screen.y);
          float2 shrunk = u.screen.xy * 0.5 + d / R * swell * reach;
          float2 at = mix(v.px, shrunk, glass);
          float span = mix(1.0, reach / R, glass);
          float3 c = float3(0.0);
          if (span > 1.6) {
            for (int i = 0; i < 9; i++) {
              float turn = float(i) * 2.399963;
              float out_ = sqrt(float(i) / 9.0) * span * 0.62;
              c += SAMPLE(tex0, folded((at + float2(cos(turn), sin(turn)) * out_) / u.screen.xy)).rgb;
            }
            c /= 9.0;
          } else {
            c = SAMPLE(tex0, folded(at / u.screen.xy)).rgb;
          }
          float2 beyond = max(abs(at / u.screen.xy - 0.5) - 0.5, float2(0.0));
          c *= 1.0 - 0.72 * saturate((beyond.x * u.screen.x + beyond.y * u.screen.y) / reach * 2.4);
          float2 n = d / R;
          if (v.a.x > 0.002) {
            float swirl = r * 2.6 - u.screen.w * 0.55;
            float2 q = float2(n.x * cos(swirl) - n.y * sin(swirl), n.x * sin(swirl) + n.y * cos(swirl));
            float mist = cloud(tex2, q * 1.7 + float2(3.0, u.screen.w * 0.16));
            float3 smoke = mix(u.sky1.rgb * 1.6 + 0.02, tint * 0.62, smoothstep(0.30, 0.78, mist));
            c = mix(c, sqrt(smoke) * 0.86, saturate(v.a.x * (1.25 + 0.5 * mist) - 0.25 * (1.0 - v.a.x)));
          }
          float z = sqrt(saturate(1.0 - r * r));
          float edge = pow(1.0 - z, 3.0);
          c *= 1.0 - glass * 0.62 * smoothstep(0.62, 0.99, r);
          float3 light = tint * edge * 0.85 + float3(1.0) * bell((1.0 - r) * R, 1.6 * u.screen.z) * 0.55;
          float2 spot = n - float2(-0.42, -0.50);
          light += float3(1.0) * 0.60 * smoothstep(0.30, 0.0, length(spot * float2(0.8, 1.6) + float2(spot.y, spot.x) * 0.5));
          light += tint * 0.28 * bell(length(n - float2(0.40, 0.52)) - 0.05, 0.11);
          c += light * glass;
          return float4(c, 1.0) * cover * v.color.a;
        END
        float slab(float2 d, float2 half_, float corner) {
          float2 q = abs(d) - half_ + corner;
          return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - corner;
        }
        FRAG(fs_pane)
          float dense = u.screen.z;
          float2 d = v.uv * v.size * 0.5;
          float off = slab(d, v.a.xy, v.a.z);
          float under = 0.0;
          if (off > -1.0) {
            float far = max(slab(d - float2(0.0, 14.0 * dense), v.a.xy, v.a.z), 0.0) / (26.0 * dense);
            under = 0.50 * v.m.z * exp(-far * far - far);
          }
          if (off > 0.5) { return float4(0.0, 0.0, 0.0, under) * u.iris.x; }
          float cover = saturate(0.5 - off);
          float deep = -off / dense;
          float2 q = abs(d) - v.a.xy + v.a.z;
          float2 n = q.x > 0.0 && q.y > 0.0 ? normalize(q) : (q.x > q.y ? float2(1.0, 0.0) : float2(0.0, 1.0));
          n *= float2(d.x < 0.0 ? -1.0 : 1.0, d.y < 0.0 ? -1.0 : 1.0);
          float thick = v.a.w * pow(saturate(1.0 - deep / 20.0), 2.5);
          float2 at = v.b.xy + (d - n * thick * 6.5 * dense) / v.b.z;
          float3 c = SAMPLE(tex0, folded(at / u.screen.xy)).rgb;
          if (v.b.z < 0.86) {
            float step_ = 0.30 / v.b.z;
            c = 0.25 * (SAMPLE(tex0, folded((at + float2(step_, step_)) / u.screen.xy)).rgb + SAMPLE(tex0, folded((at + float2(-step_, step_)) / u.screen.xy)).rgb
              + SAMPLE(tex0, folded((at + float2(step_, -step_)) / u.screen.xy)).rgb + SAMPLE(tex0, folded((at - float2(step_, step_)) / u.screen.xy)).rgb);
          }
          if (v.m.w > 0.002 && v.b.w > 0.002) {
            float near = max(1.0, v.a.y / max(v.m.y, 1.0));
            float2 seat = d / v.a.xy * float2(0.48 / near, 0.44) + 0.5;
            float3 glow = SAMPLE(tex1, float2(seat.x, v.color.a + (1.0 - v.color.a) * seat.y)).rgb;
            float2 seen = float2(d.x / v.a.x, d.y / v.m.y) / near * 0.5 + 0.5;
            float3 fight = SAMPLE(tex1, clamp(seen, 0.004, 0.996) * float2(1.0, v.color.a)).rgb;
            c = mix(c, mix(fight, glow * 0.55, smoothstep(1.2, 5.0, near)), saturate(v.m.w));
          } else if (v.m.w > 0.002) {
            float2 over = d / (u.screen.x * 0.55);
            float drift = cloud(tex2, over * 1.7 + float2(3.0 + u.screen.w * 0.10, u.screen.w * 0.16));
            float3 tint = mix(u.accent.rgb, float3(0.75, 0.88, 1.0), 0.55);
            float3 smoke = mix(u.sky1.rgb * 1.6 + 0.02, tint * 0.50, smoothstep(0.30, 0.78, drift));
            c = mix(c, sqrt(smoke) * 0.80, saturate(v.m.w * (1.25 + 0.5 * drift) - 0.25 * (1.0 - v.m.w)));
          }
          float up = 0.5 - 0.5 * n.y;
          c += float3(0.86, 0.93, 1.0) * v.a.w * (bell(deep - 0.7, 0.8) * (0.16 + 0.44 * up) + thick * 0.07);
          float hem = saturate(u.iris.y - deep * dense + 0.5);
          c = mix(c, v.color.rgb, hem * u.iris.z);
          return float4(c * cover, cover + under * (1.0 - cover)) * u.iris.x;
        END

        """#
}
