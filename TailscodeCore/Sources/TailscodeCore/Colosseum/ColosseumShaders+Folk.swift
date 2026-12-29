extension ColosseumShaders {
    /// The fighters: a face lit as a carved token, the power its effort gives off, the thing it
    /// works with in its hands, and the small machine that is work left running in the background.
    static let folk = #"""
        float mote(float2 uv, float4 kind) {
          return kind.x < 2.5 ? saturate((1.0 - uv.y) * kind.y) : saturate(kind.z - length(uv * 2.0 - 1.0) * kind.y);
        }
        float ember(float there, float2 at, float4 ends) {
          return there * mix(mix(-1.0 - ends.x, ends.y, at.x), mix(ends.z, ends.w, at.x), at.y);
        }
        FRAG(fs_cast)
          if (v.b.x < -0.5) {
            float heat = ember(CRISP(tex0, v.uv).a, v.size, v.b);
            float there = saturate(heat * 1.15);
            float lamp = step(1.5, v.color.a);
            float hot = saturate((heat - mix(0.80, 0.56, lamp)) / mix(0.30, 0.46, lamp)) * mix(0.7, 0.85, lamp);
            return float4(mix(v.color.rgb, mix(float3(1.0), float3(1.0, 0.94, 0.80), lamp), hot) * there, there);
          }
          if (v.b.x > 1.5) {
            float there = mote(v.uv, v.b) * v.color.a;
            return float4(v.color.rgb * there, there);
          }
          if (v.b.x > 0.5) { return float4(0.0, 0.0, 0.0, smoothstep(1.0, v.b.y, length(v.uv * 2.0 - 1.0))); }
          float4 c = CRISP(tex0, v.uv);
          return float4(c.rgb * c.a, c.a);
        END
        FRAG(fs_carve)
          if (v.b.x < -0.5) {
            float there = saturate(ember(CRISP(tex0, v.uv).a, v.size, v.b) * 1.15);
            return float4(0.5 * there, 0.5 * there, 0.0, there);
          }
          if (v.b.x > 1.5) { return float4(0.0, 0.0, 0.0, mote(v.uv, v.b) * v.color.a); }
          if (v.b.x > 0.5) { return float4(0.0, 0.0, 0.0, smoothstep(1.0, v.b.y, length(v.uv * 2.0 - 1.0))); }
          float a = CRISP(tex0, v.uv).a;
          return float4(CRISP(tex1, v.uv).rgb * a, a);
        END
        float3 dyed(float3 c, float turn) {
          if (abs(turn) < 0.01) { return c; }
          float3 axis = float3(0.57735);
          float3 round = c * cos(turn) + cross(axis, c) * sin(turn) + axis * dot(axis, c) * (1.0 - cos(turn));
          float top = max(c.r, max(c.g, c.b));
          float grey = 1.0 - clamp((top - min(c.r, min(c.g, c.b))) / max(top, 0.001) * 1.6, 0.0, 1.0);
          float3 stain = 0.66 + 0.66 * cos(float3(turn) - float3(0.0, 2.094, 4.189));
          return max(round, float3(0.0)) * mix(float3(1.0), stain, 0.62 * grey);
        }
        FRAG(fs_face)
          float2 at = v.a.xy + (v.uv * 0.5 + 0.5) * v.a.zw;
          float4 c = SAMPLE(tex0, at);
          if (v.b.x < 0.0) {
            float4 skin = SAMPLE(tex2, float2(at.x * 2.0 / 3.0, at.y));
            if (skin.a + c.a < 0.004) { return float4(0.0); }
            float4 cut = SAMPLE(tex2, float2((at.x + 2.0) / 3.0, at.y * 0.5));
            float3 way = cut.rgb / max(cut.a, 0.004);
            float3 n = way * 2.0 - 1.0;
            float s = sin(v.m.x);
            float k = cos(v.m.x);
            n = float3(n.x * v.b.y, -n.y, max(n.z, 0.02));
            n = normalize(float3(n.x * k - n.y * s, n.x * s + n.y * k, n.z));
            float3 base = skin.rgb / max(skin.a, 0.004);
            base = dyed(base * base, v.m.w);
            float3 here = SAMPLE(tex1, v.px / u.screen.xy).rgb;
            float3 near = SAMPLE(tex1, (v.px + n.xy * abs(v.size.y) * 0.46) / u.screen.xy).rgb;
            float3 moon = normalize(float3((u.mood.xy - v.px) / u.screen.y, 0.42));
            float keyed = saturate(dot(n, moon) * 0.8 + 0.2);
            float edge = 1.0 - n.z;
            edge = edge * edge;
            float3 glint = float3(pow(saturate(dot(n, normalize(moon + float3(0.0, 0.0, 1.0)))), 26.0));
            float3 lit = base * (0.62 + u.key.rgb * keyed * 0.46 + here * 0.32 + near * 0.82);
            lit += (u.key.rgb * keyed * 0.30 + near * 0.85) * edge * (0.25 + base) + u.key.rgb * glint * 0.10;
            float most = max(max(lit.r, lit.g), max(lit.b, 0.001));
            float over = max(most - 0.60, 0.0);
            lit *= (most - over + 0.36 * (1.0 - exp(-over / 0.36))) / most;
            lit = mix(lit, base, saturate(1.0 - way.z * 2.0));
            lit = mix(lit, float3(luma(lit)) * float3(0.62, 0.78, 1.0), v.b.z);
            lit = mix(lit, float3(1.0), v.b.w);
            float under = skin.a * v.m.z * (1.0 - c.a);
            return float4(sqrt(saturate(lit)) * under + mix(c.rgb, float3(c.a), v.b.w), under + c.a) * v.color.a;
          }
          if (c.a < 0.004) { return float4(0.0); }
          float2 step_ = v.a.zw / v.size * v.b.x;
          float2 lean = float2(v.b.y, 1.0);
          float toward = SAMPLE(tex0, at + float2(-1.6, -2.4) * step_ * lean).a;
          float away = SAMPLE(tex0, at + float2(1.4, 2.4) * step_ * lean).a;
          float deep = SAMPLE(tex0, at + float2(3.2, 5.2) * step_ * lean).a;
          float rim = saturate(c.a - toward);
          float low = saturate(c.a - away) * 0.6 + saturate(c.a - deep) * 0.4;
          float3 base = c.rgb / c.a;
          base = dyed(base * base, v.m.w);
          float3 lamp = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          float3 lit = base * (0.74 + luma(u.key.rgb) * 0.20 + lamp * 1.1 - v.uv.y * 0.10);
          lit = lit * (1.0 - 0.55 * low) + (u.key.rgb * 0.34 + lamp * 0.9 + base * 0.35) * rim;
          lit = mix(lit, float3(luma(lit)) * float3(0.62, 0.78, 1.0), v.b.z);
          lit = mix(lit, float3(1.0), v.b.w);
          float a = v.color.a;
          return float4(sqrt(saturate(lit)) * c.a * a, c.a * a);
        END
        FRAG(fs_aura)
          float2 p = v.uv * float2(v.b.w, v.a.w) * 0.5;
          float tall = v.a.w;
          float y = tall * 0.5 - p.y - 0.16;
          float top = max(tall - 0.20, 0.6);
          float t = u.screen.w * v.a.y + v.m.z * 13.0;
          float spiked = v.a.x;
          float rise = saturate((y - 0.18) / (top - 0.18));
          float wide = (0.44 + 0.17 * v.a.z) * (1.0 - 0.72 * rise * rise);
          float tip = 1.0 - smoothstep(0.66, 0.97, y / top);
          float along = y < 0.44 ? (0.44 - y) / 0.62 : (y - 0.44) / (top * 0.80 - 0.44);
          float leap = mix(0.34, 2.30, sqrt(rise)) * (0.25 + 0.75 * tip);
          if (y < -0.15 || y > top || length(float2(max(abs(p.x) - 0.28, 0.0) / wide, along)) > 1.0 + 0.56 * leap) { return float4(0.0); }
          float sway = grain(tex2, float2(p.x * 2.1 + v.m.z * 5.0, y * 1.5 - t * 1.5)) - 0.5;
          float fine = grain(tex2, float2(p.x * 6.2 - v.m.z * 3.0, y * 2.6 - t * 3.0)) - 0.5;
          float x = p.x + (sway * 0.40 + fine * 0.16) * smoothstep(0.10, 0.95, y);
          float r = length(float2(x / wide, along));
          float tongue = grain(tex2, float2(x * 7.6 + v.m.z * 2.0, y * 1.15 - t * 2.3)) * 0.70 + grain(tex2, float2(x * 15.0 - v.m.z, y * 2.1 - t * 3.7)) * 0.30;
          tongue = mix(tongue, 1.0 - abs(2.0 * tongue - 1.0), spiked * 0.45);
          float body = 1.0 - r + (tongue - 0.44) * leap;
          float fill = smoothstep(0.0, mix(0.34, 0.15, spiked), body);
          float hot = smoothstep(0.20, 1.05, body);
          float rim = bell(body - 0.09, 0.055) * (0.16 + 0.40 * spiked);
          float3 deep = v.color.rgb * v.color.rgb * 1.12 + v.color.rgb * 0.08;
          float3 c = mix(deep, v.b.rgb, saturate(hot * 0.66 + rim * 0.55));
          float a = fill * (0.44 + 0.42 * hot) + rim * fill;
          a *= v.color.a * smoothstep(-0.15, 0.10, y) * smoothstep(1.0, 0.86, y / top);
          return float4(c * a, a * 0.70);
        END
        float3 forged(float3 base, float shade, float3 lamp, float3 keyed) {
          return base * (0.28 + shade * 1.05 * keyed + lamp * 2.0) + float3(1.0) * pow(saturate(shade), 6.0) * 0.55;
        }
        FRAG(fs_gear)
          int kind = int(v.m.y + 0.5);
          float2 p = float2(v.uv.x * abs(v.size.x) / v.size.y, v.uv.y);
          float l = 0.5 - p.y * 0.5;
          float x = p.x;
          float px = 2.0 / v.size.y;
          float3 accent = v.color.rgb;
          float heft = v.a.x;
          float3 lamp = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          float3 keyed = u.key.rgb * 0.8 + u.ambient.rgb;
          float3 steel = float3(0.62, 0.68, 0.76);
          float3 gold = float3(0.95, 0.66, 0.22);
          float3 wood = float3(0.26, 0.14, 0.07);
          float cover = 0.0;
          float3 c = float3(0.0);
          float3 glow = float3(0.0);
          if (kind == 0) {
            float tip = smoothstep(1.0, 0.80, l);
            float half_width = (0.085 + 0.022 * heft) * (0.35 + 0.65 * tip) * step(l, 0.995);
            float blade = max(abs(x) - half_width * smoothstep(1.0, 0.86, l), max(0.26 - l, l - 0.99) * 2.0);
            float a = saturate(0.5 - blade / px);
            float ridge = x < 0.0 ? 0.95 : 0.42;
            ridge += 0.5 * bell(abs(x) - half_width * 0.86, 0.012);
            c = forged(steel, ridge, lamp, keyed);
            c = mix(c, accent, 0.55 * bell(x, 0.018) * step(0.30, l));
            glow = accent * (bell(max(blade, 0.0), 0.10) * 0.40) * step(0.22, l);
            cover = a;
            float guard = box(float2(x, (l - 0.245) * 2.0), float2(0.21 + 0.035 * heft, 0.036), 0.03);
            a = saturate(0.5 - guard / px);
            c = mix(c, forged(gold, 0.75 - x * 1.2, lamp, keyed), a); cover = max(cover, a);
            float grip = box(float2(x, (l - 0.13) * 2.0), float2(0.045, 0.2), 0.03);
            a = saturate(0.5 - grip / px);
            c = mix(c, wood * (0.7 + 0.6 * step(0.5, fract(l * 34.0 + x * 3.0))) * (0.6 + keyed), a); cover = max(cover, a);
            float pommel = length(float2(x, (l - 0.03) * 2.0)) - 0.065;
            a = saturate(0.5 - pommel / px);
            c = mix(c, forged(gold, 0.8 - x * 4.0, lamp, keyed), a); cover = max(cover, a);
          } else if (kind == 1) {
            float rod = box(float2(x, (l - 0.42) * 2.0), float2(0.038, 0.80), 0.03);
            float a = saturate(0.5 - rod / px);
            c = forged(wood * 1.6, 0.6 - x * 8.0, lamp, keyed); cover = a;
            float2 o = float2(x, (l - 0.86) * 2.0);
            float claw = abs(length(o) - 0.17) - 0.028;
            claw = max(claw, o.y - 0.13);
            a = saturate(0.5 - claw / px);
            c = mix(c, forged(gold, 0.7 - x * 2.0 + o.y, lamp, keyed), a); cover = max(cover, a);
            float orb = length(o) - 0.115;
            a = saturate(0.5 - orb / px);
            float shine = bell(length(o - float2(-0.035, 0.04)), 0.05);
            c = mix(c, accent * (0.75 + 0.5 * bell(length(o), 0.08)) + shine, a); cover = max(cover, a);
            glow = accent * bell(max(orb, 0.0), 0.16) * (0.75 + 0.25 * sin(u.screen.w * 6.0));
          } else if (kind == 2) {
            float rod = box(float2(x, (l - 0.38) * 2.0), float2(0.042, 0.74), 0.03);
            float a = saturate(0.5 - rod / px);
            c = forged(wood * 1.5, 0.6 - x * 7.0, lamp, keyed); cover = a;
            float2 o = float2(x, (l - 0.80) * 2.0);
            float head = box(o, float2(0.33 + 0.03 * heft, 0.165), 0.035);
            a = saturate(0.5 - head / px);
            float face = smoothstep(0.24, 0.26, abs(x));
            c = mix(c, forged(steel * 0.72, 0.62 + o.y * 1.8 - face * 0.12, lamp, keyed), a);
            c = mix(c, forged(gold, 0.7 + o.y, lamp, keyed), a * bell(abs(x) - 0.19, 0.022));
            c = mix(c, accent, a * bell(box(o, float2(0.075), 0.02), 0.018));
            cover = max(cover, a);
            glow = accent * bell(max(head, 0.0), 0.10) * 0.35;
          } else if (kind == 3) {
            float rod = box(float2(x, (l - 0.22) * 2.0), float2(0.048, 0.42), 0.04);
            float a = saturate(0.5 - rod / px);
            c = forged(wood * 1.7, 0.6 - x * 7.0, lamp, keyed); cover = a;
            float2 o = float2(x, (l - 0.68) * 2.0);
            float lens = length(o) - 0.245;
            a = saturate(0.5 - lens / px);
            float glint = bell(o.x * 0.7 + o.y * 0.7 - 0.12, 0.05);
            c = mix(c, accent * 0.35 + glint * 0.6, a * 0.62); cover = max(cover, a * 0.62);
            float ring = abs(lens) - 0.035;
            a = saturate(0.5 - ring / px);
            c = mix(c, forged(gold, 0.72 + o.y * 1.2 - o.x, lamp, keyed), a); cover = max(cover, a);
            glow = accent * bell(max(lens, 0.0), 0.14) * 0.5;
          } else if (kind == 4) {
            float2 o = float2(x + 0.10, (l - 0.5) * 2.0);
            float bend = atan2(o.y + 0.35, o.x + 0.75);
            float mid = length(o - float2(-0.75, -0.35)) - 0.86;
            float along = saturate((bend + 0.52) / 1.45);
            float wide = mix(0.035, 0.20, along * along);
            float horn = max(abs(mid) - wide, max(-0.52 - bend, bend - 0.95) * 0.86);
            float a = saturate(0.5 - horn / px);
            c = forged(mix(gold, float3(0.90, 0.84, 0.70), 0.6), 0.6 - mid * 3.0, lamp, keyed);
            c = mix(c, gold * 0.7, step(0.86, along) + bell(along - 0.35, 0.04) + bell(along - 0.08, 0.05));
            cover = a;
            glow = accent * bell(max(horn, 0.0), 0.10) * 0.45;
          } else if (kind == 5) {
            float2 o = float2(abs(x), (l - 0.5) * 2.0 - abs(x) * 0.22);
            float page = box(o - float2(0.27, 0.0), float2(0.27, 0.34), 0.03);
            float a = saturate(0.5 - page / px);
            float lines = smoothstep(0.30, 0.38, abs(fract(o.y * 9.0) - 0.5)) * step(0.06, o.x) * step(o.x, 0.46);
            c = mix(float3(0.93, 0.87, 0.72), accent * 0.8, lines * 0.8) * (0.45 + keyed * 0.6 + lamp);
            c *= 0.72 + 0.28 * smoothstep(0.0, 0.12, o.x);
            cover = a;
            glow = accent * (bell(max(page, 0.0), 0.16) * 0.7);
          } else if (kind == 6) {
            float2 o = float2(x, (l - 0.5) * 2.0);
            float globe = length(o) - 0.26;
            float a = saturate(0.5 - globe / px);
            float2 g = o / 0.26;
            float z = sqrt(saturate(1.0 - dot(g, g)));
            float land = smoothstep(0.48, 0.54, wisp(tex2, float2(g.x / max(z, 0.2) * 1.1 + u.screen.w * 0.5, g.y * 2.0) + 3.0));
            c = mix(accent * 0.55, float3(0.72, 0.95, 0.70), land) * (0.35 + 0.8 * saturate(z * 0.6 - g.x * 0.4 + g.y * 0.5));
            cover = a;
            float2 tilt = float2(o.x * 0.94 + o.y * 0.34, (o.y * 0.94 - o.x * 0.34) * 3.4);
            float ring = abs(length(tilt) - 0.42) - 0.03;
            a = saturate(0.5 - ring / px / 1.8) * (globe < 0.0 && tilt.y > 0.0 ? 0.0 : 1.0);
            c = mix(c, accent * 1.2 + 0.25, a); cover = max(cover, a);
            glow = accent * bell(max(globe, 0.0), 0.20) * 0.6;
          } else {
            float r = length(p);
            float ball = r - 0.62;
            float a = saturate(0.5 - ball / px);
            float lightly = saturate(0.55 - p.x * 0.45 - p.y * 0.62);
            c = accent * (0.30 + 0.85 * lightly * keyed + lamp * 1.1) + 0.30 * bell(length(p - float2(-0.22, -0.28)), 0.2);
            cover = a;
          }
          cover *= v.color.a;
          float3 lights = glow * v.a.y * v.color.a * (1.0 - cover);
          return float4(sqrt(saturate(tone(c))) * cover + lights, cover);
        END
        FRAG(fs_engine)
          float2 p = v.uv;
          float px = 2.0 / v.size.y;
          float3 lamp = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          float3 keyed = u.key.rgb * 0.8 + u.ambient.rgb;
          float3 brass = float3(0.80, 0.54, 0.20);
          float3 iron = float3(0.24, 0.27, 0.32);
          float turn = v.a.x;
          float2 o = p - float2(-0.20, 0.20);
          float s = sin(turn);
          float k = cos(turn);
          float2 g = float2(o.x * k - o.y * s, o.x * s + o.y * k);
          float around = atan2(g.y, g.x);
          float teeth = smoothstep(-0.25, 0.25, cos(around * 9.0)) * 0.085;
          float r = length(o);
          float cog = max(r - 0.50 - teeth, 0.17 - r);
          float a = saturate(0.5 - cog / px);
          float3 c = forged(brass, 0.55 - o.y * 0.6 - o.x * 0.4 + 0.25 * bell(r - 0.44, 0.03), lamp, keyed);
          c *= 1.0 - 0.35 * bell(r - 0.30, 0.05);
          float cover = a;
          float2 h = p - float2(0.44, 0.52);
          float2 g2 = float2(h.x * cos(-turn * 1.6) - h.y * sin(-turn * 1.6), h.x * sin(-turn * 1.6) + h.y * cos(-turn * 1.6));
          float small = max(length(h) - 0.27 - smoothstep(-0.25, 0.25, cos(atan2(g2.y, g2.x) * 6.0)) * 0.07, 0.09 - length(h));
          a = saturate(0.5 - small / px);
          c = mix(c, forged(iron * 1.8, 0.55 - h.y - h.x * 0.6, lamp, keyed), a);
          cover = max(cover, a);
          float base = box(p - float2(0.0, 0.88), float2(0.86, 0.10), 0.04);
          a = saturate(0.5 - base / px);
          c = mix(c, forged(iron, 0.6 - (p.y - 0.88) * 3.0, lamp, keyed), a);
          cover = max(cover, a);
          float2 bulb = p - float2(0.44, -0.10);
          float eye = length(bulb) - 0.12;
          a = saturate(0.5 - eye / px);
          float beat = 0.6 + 0.4 * sin(u.screen.w * v.a.y);
          c = mix(c, v.color.rgb * (0.5 + beat), a);
          cover = max(cover, a);
          float post = box(p - float2(0.44, 0.10), float2(0.03, 0.13), 0.01);
          a = saturate(0.5 - post / px) * (1.0 - a);
          c = mix(c, iron * 1.4 * keyed, a);
          cover = max(cover, a);
          float3 glow = v.color.rgb * bell(max(eye, 0.0), 0.22) * beat * 0.7;
          cover *= v.color.a;
          return float4(sqrt(saturate(tone(c))) * cover + glow * v.color.a * (1.0 - cover), cover);
        END

        """#
}
