extension ColosseumShaders {
    /// Where the corners go of what lies on the arena's floor, seen at the same slant as the floor is, and
    /// of what drifts through its air: a whole handful to one quad, each on a way of its own that is worked
    /// out from its number and the time, so nobody has to move them.
    static let ground = #"""
        VERT(vs_lie)
          float2 c = float2(float(vid & 1), float((vid >> 1) & 1)) * 2.0 - 1.0;
          float s = sin(q.m.x);
          float k = cos(q.m.x);
          float2 d = c * q.rect.zw * 0.5;
          float2 at = q.rect.xy + float2(d.x * k - d.y * s, d.x * s + d.y * k);
          v.uv = c;
          v.px = at;
          v.size = q.rect.zw;
          v.color = q.color;
          v.a = q.a;
          v.b = q.b;
          v.m = q.m;
          float4 to = seen(KIT float3(at.x, 0.004, at.y));
          STAND(to);
        DONE
        VERT(vs_mote)
          int one = vid / 6;
          int corner = min(max(vid - one * 6 - 1, 0), 3);
          float2 c = float2(float(corner & 1), float((corner >> 1) & 1)) * 2.0 - 1.0;
          float n = float(one) + q.m.z * 97.0;
          float2 h = hash2(float2(n, q.m.z + 3.7));
          float2 g = hash2(float2(n + 51.3, q.m.z + 8.1));
          float kind = q.m.y;
          float lasts = q.a.w * (0.7 + 0.6 * g.x);
          float life = (u.screen.w + h.x * 40.0) / lasts;
          float turn = floor(life);
          float t = life - turn;
          float2 e = hash2(float2(n + turn * 7.3, turn + 1.9));
          float3 at = float3((e.x - 0.5) * q.rect.z, e.y * q.b.w, (g.y - 0.5) * q.rect.w) + float3(q.rect.x, 0.0, q.rect.y);
          float sway = sin(u.screen.w * (0.7 + g.x) + n) * 0.22 + sin(u.screen.w * (1.9 + h.y) + n * 1.7) * 0.08;
          at += q.b.xyz * t * lasts + float3(sway, 0.10 * sway, sway * 0.6) * q.a.z;
          float4 to = seen(KIT at);
          float size = q.a.x * (0.5 + 1.1 * h.y * h.y);
          float shows = smoothstep(0.0, 0.14, t) * smoothstep(1.0, 0.62, t) * smoothstep(1.2, 2.6, to.w) * step(float(one), q.a.y - 0.5);
          float spin = kind > 2.5 && kind < 4.5 ? sin(u.screen.w * (1.2 + g.x * 1.6) + n) * 1.4 : 0.0;
          float s = sin(spin);
          float k = cos(spin);
          float2 wide = kind > 4.5 ? float2(0.16, 1.7) : (kind > 2.5 ? float2(1.0, 0.45 + 0.35 * k) : float2(1.0));
          float2 off = c * wide * size * u.ray[0].w;
          off = float2(off.x * k - off.y * s, off.x * s + off.y * k);
          to.xy += off * 2.0 / u.screen.xy * float2(1.0, -1.0) * step(0.001, shows);
          v.uv = c;
          v.px = float2(t, h.y);
          v.size = float2(size * u.ray[0].w / max(to.w, 0.1), n);
          v.color = float4(q.color.rgb, q.color.a * shows);
          v.a = q.a;
          v.b = q.b;
          v.m = q.m;
          STAND(to);
        DONE

        """#

    /// A raid's arena, painted and lit: what is far, the floor and what lies on it, the air, the soldiers,
    /// and the one that is fought set in among them.
    static let arena = #"""
        FRAG(fs_vista)
          float2 t = v.a.xy + (v.uv * 0.5 + 0.5) * v.a.zw;
          float3 c = SAMPLE(tex0, t).rgb;
          float2 way = (v.b.yz + t * float2(v.b.w, v.m.w) - u.bowl.xy) / u.bowl.z;
          float rows = smoothstep(0.150, 0.125, -way.y) * smoothstep(-0.050, -0.030, -way.y);
          c *= 0.86 - 0.26 * rows;
          float cheer = u.pit[3].x;
          if (cheer > 0.01 && rows > 0.0) {
            float2 seat = floor(way * float2(230.0, 170.0));
            float2 who = hash2(seat);
            float jump = saturate(sin(u.screen.w * (7.0 + who.x * 5.0) + who.y * 6.28));
            c *= 1.0 + rows * cheer * (0.55 * jump * step(0.35, who.x) + 0.10);
            float flash = step(0.994, hash1(seat + floor(u.screen.w * 9.0 + who.x * 9.0)));
            c += rows * cheer * flash * 0.55;
          }
          float3 light = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          c = c * (1.0 + light * 0.55) + light * 0.028;
          float2 edge = (v.px / u.screen.xy * 2.0 - 1.0) * float2(0.62, 0.70);
          c *= v.color.a * (1.0 - 0.62 * smoothstep(0.28, 0.98, dot(edge, edge)));
          c = mix(c, show(u.pit[3].yzw), v.b.x * bell(way.y - 0.02, 0.16));
          return float4(c, 1.0);
        END
        float scratch(float2 p, float2 cell, float lean) {
          float2 a = hash2(cell * 1.7 + lean);
          float2 b = hash2(cell * 2.3 + lean + 5.0);
          float2 from = floor(a * 2.99) * float2(0.30, 0.40) - float2(0.30, 0.40);
          float2 to = floor(b * 2.99) * float2(0.30, 0.40) - float2(0.30, 0.40);
          return segment(p, from, to + step(length(to - from), 0.01) * float2(0.30, 0.40));
        }
        FRAG(fs_floor)
          float2 at = v.uv * v.a.x;
          float seed = v.a.y;
          float r = length(at);
          float turn = atan2(at.y, at.x);
          float inner = 0.0;
          float outer = 1.15;
          float count = 0.0;
          float ring = 0.0;
          if (r > 6.52) { inner = 6.52; outer = 7.0; count = 64.0; ring = 6.0; }
          else if (r > 5.0) { inner = 5.0; outer = 6.52; count = 26.0; ring = 5.0; }
          else if (r > 3.34) { inner = 3.34; outer = 5.0; count = 18.0; ring = 4.0; }
          else if (r > 2.96) { inner = 2.96; outer = 3.34; count = 0.0; ring = 3.0; }
          else if (r > 1.15) { inner = 1.15; outer = 2.96; count = 10.0; ring = 2.0; }
          float groove = min(r - inner, outer - r);
          float slab = 0.5;
          if (count > 0.0) {
            float place = turn / 6.28318 * count + ring * 0.37;
            float one = floor(place);
            float f = place - one;
            groove = min(groove, (0.5 - abs(f - 0.5)) / count * 6.28318 * r);
            slab = hash1(float2(wrap(one, count), ring + seed));
          }
          groove += (fbm(at * 7.0 + seed) - 0.47) * 0.050 + (noise(at * 31.0) - 0.5) * 0.012;
          float2 warped = at * 0.92 + float2(fbm(at * 1.7 + seed), fbm(at * 1.7 + 9.0 + seed)) * 0.9;
          float3 split = cells(warped + seed * 3.0);
          float where_ = smoothstep(0.50, 0.70, fbm(at * 0.55 + seed * 1.3 + 4.0));
          float crack = (split.y - split.x) * 0.42 + (1.0 - where_) * 0.30 + noise(at * 26.0) * 0.010;
          float3 fine = cells(warped * 2.7 + 13.0);
          crack = min(crack, (fine.y - fine.x) * 0.17 + (1.0 - where_) * 0.4 + 0.012);
          float rune = 9.0;
          if (ring > 2.5 && ring < 3.5) {
            float place = turn / 6.28318 * 44.0;
            float one = floor(place);
            float2 p = float2((place - one - 0.5) * 6.28318 * r / 44.0, r - 3.15) / 0.30;
            float2 cell = float2(one, seed);
            rune = min(scratch(p, cell, 1.0), min(scratch(p, cell, 11.0), scratch(p, cell, 23.0))) * 0.30;
          }
          if (r < 1.15) {
            float back = turn + 0.3;
            float star = 9.0;
            for (int i = 0; i < 7; i++) {
              float a = float(i) * 6.28318 / 7.0 + back;
              float b = a + 6.28318 * 3.0 / 7.0;
              star = min(star, segment(at, float2(cos(a - turn), sin(a - turn)) * 0.86, float2(cos(b - turn), sin(b - turn)) * 0.86));
            }
            rune = min(min(abs(r - 0.92), abs(r - 0.24)), star);
          }
          return float4(saturate(crack / 0.10), saturate(rune / 0.08), saturate(groove / 0.16), slab);
        END
        FRAG(fs_pit)
          float3 dir = u.ray[0].xyz + u.ray[1].xyz * v.px.x + u.ray[2].xyz * v.px.y;
          float t = -u.eye.y / min(dir.y, -0.00001);
          float2 at = u.eye.xz + dir.xz * t;
          float r = length(at);
          float size = v.a.x;
          float wide = max(t * length(dir) / u.ray[0].w * 1.4, 0.0001);
          float inside = saturate((size - r) / (wide * 1.5) + 0.5);
          float4 map = FINE(tex0, at / size * 0.5 + 0.5);
          float2 lean = float2(dFdx(map.b), dFdy(map.b));
          if (inside <= 0.0) { return float4(0.0); }
          float fine = grain(tex2, at * 23.0);
          float broad = grain(tex2, at * 2.1 + 40.0);
          float rough = grain(tex2, at * 71.0 + 9.0);
          float groove = map.b * 0.16;
          float edge = smoothstep(0.012, 0.030 + wide, groove);
          float slope = smoothstep(0.075, 0.020, groove) * edge;
          float side = dot(lean, float2(u.sun.x, -1.0)) / (length(lean) + 0.02);
          float crack = smoothstep(0.006, 0.020 + wide, map.r * 0.10);
          float3 stone = u.pit[0].rgb * (0.62 + 0.46 * map.a) * (0.74 + 0.30 * fine + 0.24 * rough);
          stone *= 0.80 + 0.42 * broad;
          float moss = smoothstep(0.56, 0.78, broad + 0.22 * (1.0 - smoothstep(0.02, 0.10, groove)) + (fine - 0.5) * 0.30) * v.a.y;
          stone = mix(stone, mix(u.grass0.rgb, u.grass1.rgb, fine) * 0.55, moss * 0.8);
          stone *= mix(0.16, 1.0, edge) * mix(0.30, 1.0, crack);
          float3 lamp = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          float lit = u.sun.w * 0.74 * (0.72 + slope * side * 0.9);
          float3 c = stone * (u.ambient.rgb * (0.85 + 0.25 * slope * side) + u.key.rgb * lit * 0.62 + lamp * 1.5);
          float3 flat_ = normalize(dir);
          float graze = pow(1.0 - saturate(-flat_.y), 5.0);
          float polish = (0.30 + 0.70 * smoothstep(0.42, 0.66, broad)) * edge * crack * (0.6 + 0.4 * rough);
          c += (u.sky2.rgb * 0.40 + u.torch.rgb * 0.10 + lamp * 0.35) * graze * polish * v.a.z;
          float breath = 0.72 + 0.28 * sin(u.screen.w * 1.3 - r * 1.1);
          float rune = map.g * 0.08;
          float line = smoothstep(0.012 + wide, 0.004, rune);
          c += u.pit[1].rgb * u.pit[1].w * breath * (line * 1.25 + exp(-rune * 34.0) * 0.22 * step(map.g, 0.995));
          c += u.pit[1].rgb * v.a.w * (1.0 - smoothstep(0.004, 0.030, map.r * 0.10)) * (0.55 + 0.45 * sin(u.screen.w * 0.9 + broad * 9.0));
          c *= 1.0 - 0.45 * smoothstep(size * 0.62, size, r);
          c += stone * u.key.rgb * 0.5 * smoothstep(0.10, 0.04, abs(size - 0.09 - r));
          c = mix(c, u.pit[3].yzw, v.b.x * smoothstep(9.0, 22.0, t * length(dir)));
          return float4(show(c), 1.0) * inside;
        END
        FRAG(fs_lie)
          int kind = int(v.m.y + 0.5);
          float t = v.m.w;
          float time = u.screen.w;
          float2 p = v.uv;
          float r = length(p);
          float turn = atan2(p.y, p.x);
          float a = 0.0;
          float hot = 0.0;
          float dark = 0.0;
          if (kind == 0) {
            float falls = saturate(1.0 - r);
            dark = falls * falls * (3.0 - 2.0 * falls);
          } else if (kind == 1) {
            float w = 0.018;
            float spin = turn + time * 0.55 + v.m.z;
            float rings = bell(r - 0.955, w) + bell(r - 0.83, w * 0.8) + bell(r - 0.47, w * 0.8) + 0.5 * bell(r - 0.20, w);
            float cell = spin * 26.0 / 6.28318;
            float2 g = float2((fract(cell) - 0.5) * 6.28318 * r / 26.0, r - 0.893) / 0.115;
            float2 id = float2(floor(cell), v.m.z);
            float rune = step(abs(r - 0.893), 0.058) * step(0.42, hash1(id + floor(g * 3.0 + 9.0))) * step(abs(g.x), 0.62);
            float back = -spin * 1.6;
            float tri = cos(floor(0.5 + back / 2.0944) * 2.0944 - back) * r;
            float tri2 = cos(floor(0.5 + (back + 1.0472) / 2.0944) * 2.0944 - back - 1.0472) * r;
            float star = (bell(tri - 0.413, w * 0.8) + bell(tri2 - 0.413, w * 0.8)) * step(r, 0.83);
            float around = fract(turn / 6.28318 + 0.25);
            float drawn = smoothstep(0.0, 0.05, t * 1.08 - around);
            a = (rings + rune * 0.7 + star * 0.85) * drawn + 0.12 * smoothstep(1.0, 0.2, r) * t;
            a *= smoothstep(1.0, 0.985, r);
            hot = (rings + star) * 0.30 * drawn + bell(t * 1.08 - around, 0.02) * step(r, 0.99) * step(0.80, r) * 0.6;
          } else if (kind == 2) {
            float front = t;
            float w = 0.03 + 0.10 * t;
            float off = r - front * 0.94;
            float torn = 0.75 + 0.5 * grain(tex2, float2(turn * 9.0, time * 3.0 + v.m.z));
            a = (bell(off, w) + 0.35 * smoothstep(-0.42, 0.0, off) * step(off, 0.0)) * torn * (1.0 - t) * smoothstep(1.0, 0.92, r);
            hot = bell(off, w * 0.45) * (1.0 - t) * 0.8;
          } else if (kind == 3) {
            float rim = bell(r - 0.975, 0.018);
            float fill = step(r, t) * 0.30 + 0.16;
            float move = 0.5 + 0.5 * sin((r - time * 0.42) * 34.0);
            a = (rim * 1.5 + fill * (0.62 + 0.38 * move) * smoothstep(0.985, 0.975, r) + bell(r - t, 0.03) * 0.5) * smoothstep(1.0, 0.99, r);
            hot = rim * 0.45;
          } else if (kind == 4) {
            float cell = turn * 11.0 / 6.28318 + grain(tex2, float2(r * 7.0 + v.m.z, 3.0)) * 0.9;
            float spoke = abs(fract(cell) - 0.5);
            float reach = 0.42 + 0.58 * hash1(float2(floor(cell), v.m.z));
            float w = 0.10 * (1.0 - r / reach) / max(r * 2.2, 0.35);
            float open = smoothstep(w, w * 0.3, spoke) * step(r, reach * min(t * 5.0, 1.0));
            float pit = smoothstep(0.24, 0.10, r + (grain(tex2, p * 9.0 + v.m.z) - 0.5) * 0.10);
            float cools = 1.0 - smoothstep(0.10, 0.85, t);
            dark = max(open, pit) * 0.85 * smoothstep(1.0, 0.85, t);
            a = (open * 0.9 + pit * 0.5 + bell(r, 0.36) * 0.35) * cools * cools;
            hot = open * cools * cools * 0.5;
          } else if (kind == 5) {
            float rim = 0.80 + (wisp(tex2, float2(turn * 2.2 + v.m.z, time * 0.12)) - 0.5) * 0.36 * smoothstep(0.0, 0.3, 3.1416 - abs(turn)) ;
            float deep = (rim * t - r);
            float inside = smoothstep(0.0, 0.03, deep);
            float2 flow = p * 3.1 + float2(time * 0.06, -time * 0.05);
            float sheen = wisp(tex2, flow) - 0.5 + 0.5 * bell(deep, 0.05);
            dark = inside * 0.55;
            a = inside * (0.34 + 0.70 * smoothstep(0.05, 0.30, sheen));
            hot = inside * smoothstep(0.24, 0.36, sheen) * 0.30;
          } else if (kind == 6) {
            float falls = saturate(1.0 - r);
            a = falls * falls;
          } else if (kind == 7) {
            float beat = 0.5 + 0.5 * sin(time * 4.0);
            float arcs = smoothstep(0.30, 0.34, abs(fract(turn * 4.0 / 6.28318 + time * 0.10) - 0.5));
            a = bell(r - 0.88, 0.05) * (0.35 + 0.65 * arcs) + bell(r - 0.88, 0.16) * 0.25 * beat;
            hot = bell(r - 0.88, 0.03) * arcs * 0.5;
          } else if (kind == 8) {
            float side = abs(p.x);
            float rim = bell(side - 0.93, 0.05) + bell(p.y - 1.0, 0.012);
            float move = 0.5 + 0.5 * sin((p.y + time * 0.9) * 26.0);
            a = (rim + (0.16 + 0.30 * step(p.y * 0.5 + 0.5, t)) * (0.6 + 0.4 * move)) * smoothstep(1.0, 0.97, side);
            hot = rim * 0.4;
          } else {
            dark = SAMPLE(tex0, v.a.xy + (p * 0.5 + 0.5) * v.a.zw).r;
          }
          float3 light = (v.color.rgb * a + hot) * v.color.a;
          float k = saturate(dark * v.b.x);
          return float4(light * saturate(1.0 - k * 0.3), k + (1.0 - k) * saturate(luma(light)) * v.b.y);
        END
        FRAG(fs_mote)
          float2 p = v.uv;
          float kind = v.m.y;
          float r = length(p);
          float a = 0.0;
          float3 c = v.color.rgb;
          if (kind < 0.5) {
            float beats = 0.70 + 0.30 * sin(u.screen.w * 13.0 + v.size.y * 3.0);
            a = (bell(r, 0.22) * 1.2 + bell(r, 0.50) * 0.35) * beats * smoothstep(1.0, 0.8, r);
            c = mix(c, float3(1.0, 0.92, 0.72), bell(r, 0.20) * 0.8);
            return float4(c * a * v.color.a, 0.0);
          }
          if (kind < 1.5) {
            a = smoothstep(1.0, 0.35, r) * 0.75;
          } else if (kind < 2.5) {
            float pop = smoothstep(0.55, 0.62, v.px.x);
            a = (bell(r - 0.80, 0.10) * 0.8 + bell(length(p - float2(-0.30, -0.34)), 0.18) * 0.9 + 0.10 * step(r, 0.85)) * (1.0 - pop) * step(r, 1.0);
          } else if (kind < 3.5) {
            float leaf = abs(p.y) - 0.42 * (1.0 - p.x * p.x);
            a = smoothstep(0.06, -0.06, leaf);
            c *= 0.72 + 0.28 * smoothstep(-0.2, 0.2, p.y) + 0.35 * bell(p.y, 0.06);
          } else if (kind < 4.5) {
            float2 g = floor((p * 0.5 + 0.5) * float2(3.0, 5.0));
            float2 f = fract((p * 0.5 + 0.5) * float2(3.0, 5.0));
            float on = step(0.46, hash1(g + floor(v.size.y) + floor(u.screen.w * 1.5 + v.px.y * 7.0)));
            a = on * step(0.14, f.x) * step(f.x, 0.86) * step(0.14, f.y) * step(f.y, 0.86);
          } else {
            a = smoothstep(1.0, 0.0, abs(p.x)) * smoothstep(1.0, 0.2, abs(p.y)) * 0.7;
          }
          a *= v.color.a;
          return float4(c * a, a);
        END
        FRAG(fs_troop)
          float2 t = v.a.xy + (float2(v.uv.x * v.b.w, v.uv.y) * 0.5 + 0.5) * v.a.zw;
          float4 c = SAMPLE(tex0, t);
          if (c.a < 0.004) { return float4(0.0); }
          float3 base = c.rgb;
          float red = saturate((base.r - max(base.g, base.b)) * 2.6 - 0.12);
          float bright = max(base.r, max(base.g, base.b));
          float3 dye = mix(float3(dot(v.color.rgb, float3(0.30, 0.59, 0.11))), v.color.rgb, 0.70);
          base = mix(base, dye * bright * 0.95, red);
          base *= base;
          float2 at = v.px / u.screen.xy;
          float3 lamp = SAMPLE(tex1, at).rgb;
          float tall = saturate(0.5 - v.uv.y * 0.5);
          float3 lit = base * (u.ambient.rgb * (0.70 + 0.5 * tall) + u.key.rgb * (0.38 + 0.40 * tall) + lamp * 1.25);
          lit += base * u.pit[2].rgb * u.pit[2].w * 0.35 * tall;
          lit = mix(lit, v.color.rgb * 1.3 + 0.35, v.b.y);
          lit = mix(lit, u.pit[3].yzw, v.b.z);
          return float4(show(lit), 1.0) * c.a * v.b.x;
        END
        FRAG(fs_lift)
          return float4(SAMPLE(tex0, v.px / u.screen.xy).rgb, 1.0);
        END
        FRAG(fs_stand)
          float2 t = v.a.xy + (v.uv * 0.5 + 0.5) * v.a.zw;
          float2 g = v.m.yz + (v.uv * 0.5 + 0.5) * float2(v.m.w, v.b.w);
          float slip = v.b.z;
          if (slip > 0.0) {
            float band = floor(t.y * 46.0 + u.screen.w * 17.0);
            float jump = step(1.0 - slip * 0.55, hash1(float2(band, floor(u.screen.w * 21.0))));
            t.x += (hash1(float2(band, 7.0)) - 0.5) * 0.16 * slip * jump;
            g = t;
          }
          float4 c = SAMPLE(tex0, t);
          float3 halo = SAMPLE(tex1, g).rgb;
          if (slip > 0.0) {
            float push = 0.012 * slip;
            c.r = SAMPLE(tex0, t + float2(push, 0.0)).r;
            c.b = SAMPLE(tex0, t - float2(push, 0.0)).b;
          }
          float gone = v.b.x;
          float3 burn = float3(0.0);
          if (gone > 0.0) {
            float rise = grain(tex2, g * float2(46.0, 60.0)) * 0.30 + grain(tex2, g * 13.0 + 5.0) * 0.34 + (1.0 - g.y) * 0.36;
            float edge = rise - gone * 1.16 + 0.06;
            float keep = smoothstep(0.0, 0.012, edge);
            burn = v.color.rgb * c.a * bell(edge - 0.012, 0.030) * 2.2;
            c *= keep;
            halo *= 1.0 - gone;
          }
          float3 lit = c.rgb + show(halo * v.b.y) * (1.0 - c.rgb * 0.75) + burn;
          return float4(lit * v.color.a, c.a * v.color.a);
        END
        FRAG(fs_blur)
          float2 t = v.uv * 0.5 + 0.5;
          float2 s = v.a.xy;
          float4 c = SAMPLE(tex0, t) * 0.227027;
          c += (SAMPLE(tex0, t + s * 1.384615) + SAMPLE(tex0, t - s * 1.384615)) * 0.316216;
          c += (SAMPLE(tex0, t + s * 3.230769) + SAMPLE(tex0, t - s * 3.230769)) * 0.070270;
          return c * v.color;
        END
        FRAG(fs_gauge)
          float2 half_size = v.size * 0.5;
          float2 p = v.uv * half_size;
          float slant = v.b.x * half_size.y;
          p.x += p.y / max(half_size.y, 0.001) * slant;
          float2 body = half_size - float2(abs(slant) + 0.5, 0.5);
          float shape = box(p, body, min(v.b.y, body.y));
          float cover = saturate(0.5 - shape);
          float along = (p.x + body.x) / (2.0 * body.x);
          float down = p.y / body.y * 0.5 + 0.5;
          float px = 1.0 / (2.0 * body.x);
          float full = saturate((v.a.x - along) / px + 0.5);
          float lags = saturate((v.a.y - along) / px + 0.5) * (1.0 - full);
          float3 ink = v.color.rgb;
          float3 c = float3(0.030, 0.034, 0.050) + 0.030 * (1.0 - down);
          float3 lit = ink * (1.12 - 0.62 * down) + 0.26 * bell(down - 0.20, 0.12);
          float flow = 0.94 + 0.12 * sin((along * 2.0 * body.x - u.screen.w * 60.0 * v.a.w) * 0.05);
          lit *= flow;
          lit += ink * 0.9 * bell((along - v.a.x) * 2.0 * body.x, body.y * 0.9) * v.a.z;
          c = mix(c, mix(float3(0.95, 0.90, 0.80), ink, 0.25) * (0.85 - 0.35 * down), lags * v.b.z);
          c = mix(c, lit, full);
          float rim = saturate(shape + 1.8 * u.screen.z);
          c = mix(c, float3(0.0), rim * 0.55);
          c *= 0.80 + 0.20 * smoothstep(0.0, 0.10, down);
          float a = cover * v.color.a;
          return float4(c * a, a * mix(0.86, 1.0, max(full, lags)));
        END

        """#
}
