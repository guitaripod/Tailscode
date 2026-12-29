extension ColosseumShaders {
    /// The hunt: the steppe it is hunted over, the grass whoever stands in it stands in, and the tiger.
    ///
    /// The steppe is one painting laid over the screen with its horizon on the camera's. What is over the horizon stands
    /// still; every row under it goes aside by as much as ground that deep does when the eye moves, which is all there is
    /// to the perspective of a plain. Its `a` is where on the painting the middle of the horizon is and how many of its
    /// widths and heights a pixel is, `b` how many pixels a row goes aside for each it is under the horizon, how high the
    /// eye is, and how much of a height of the painting a pixel is under the horizon; `m.z` whether anything moves and
    /// `m.w` how many pixels a unit is at one unit away.
    ///
    /// The tiger is two pictures out of a film of it, each bent part of the way to the other so that what is seen is the
    /// moment between them, and then lit by the moon it hunts under. Its `a` is half the size of what is drawn in the
    /// tiger's own heights, where its middle is from the ground, and how much of the second picture there is; `b` how many
    /// pixels a height is in each, across and down, less than nothing where it is turned round. The texture holds the two
    /// under one another, and under those the ways their fur faces on the left and where they go on the right.
    static let hunt = #"""
        float3 plain(WITH SHEET land, SHEET grit, float2 px, float4 a, float4 b, float focal, float still) {
          float2 d = px - u.bowl.xy;
          float under = max(d.y, 0.0);
          float unit = under / b.y;
          float x = d.x + b.x * under;
          float2 spot = float2(x / max(unit, 2.0), focal / max(unit, 2.0));
          float near = smoothstep(0.0, 1.0, under / u.screen.y * 5.0);
          float gust = grain(grit, spot * float2(0.33, 0.21) + float2(-u.screen.w * 0.55, u.screen.w * 0.10) * still);
          float ripple = grain(grit, spot * float2(1.7, 0.8) + float2(-u.screen.w * 1.6, 0.0) * still);
          x += ((gust - 0.5) * 0.16 + (ripple - 0.5) * 0.05) * unit * near;
          float2 at = float2(a.x + x * a.z, a.y + min(d.y, 0.0) * a.w + under * b.z);
          at.x = 1.0 - abs(1.0 - abs(at.x));
          float3 c = FINE(land, at).rgb;
          return c * (1.0 + (gust - 0.48) * 0.55 * near);
        }
        FRAG(fs_steppe)
          float3 c = plain(KIT tex0, tex2, v.px, v.a, v.b, v.m.w, v.m.z);
          float2 d = v.px - u.bowl.xy;
          float2 moon = (v.px - u.mood.xy) / u.mood.z;
          float far = dot(moon, moon);
          float breath = 0.5 + 0.5 * sin(u.screen.w * 0.7) * v.m.z;
          c += float3(0.30, 0.62, 0.62) * exp(-far * 0.42) * (0.10 + 0.07 * breath) * step(d.y, 0.0);
          float band = d.y / u.screen.y;
          float drift = cloud(tex2, float2(d.x / u.screen.y * 5.0 - u.screen.w * 0.07 * v.m.z, band * 22.0 + 3.0));
          float mist = exp(-band * band * 700.0) * smoothstep(0.30, 0.75, drift);
          c = mix(c, float3(0.42, 0.62, 0.64), mist * 0.34);
          float3 light = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          c = c * (1.0 + light * 0.95) + light * 0.040;
          float2 edge = (v.px / u.screen.xy * 2.0 - 1.0) * float2(0.60, 0.66);
          c *= v.color.a * (1.0 - v.color.r * smoothstep(0.26, 1.0, dot(edge, edge)));
          return float4(c, 1.0);
        END
        FRAG(fs_tuft)
          float2 d = v.px - u.bowl.xy;
          float unit = max(d.y, 1.0) / v.b.y;
          float across = (d.x + v.b.x * max(d.y, 0.0)) / unit;
          float up = 0.5 - v.uv.y * 0.5;
          float blades = 0.0;
          float shine = 0.0;
          for (int i = 0; i < 3; i++) {
            float fi = float(i);
            float bend = (grain(tex2, float2(across * 1.3 - u.screen.w * 1.5 * v.m.z, fi * 7.0)) - 0.5) * 0.24 + 0.05 * sin(u.screen.w * 2.1 * v.m.z + across * 3.0 + fi);
            float x = (across + bend * up * up) * (13.0 + fi * 5.0) + fi * 3.7;
            float one = floor(x);
            float2 h = hash2(float2(one, fi * 11.0 + v.m.y));
            float tip = (0.30 + 0.66 * h.x) * (1.0 - 0.75 * v.uv.x * v.uv.x);
            float wide = abs(x - one - 0.5 - (h.y - 0.5) * 0.4 * up) * 2.0;
            float body = 0.92 * (1.0 - up / max(tip, 0.05));
            float in_ = smoothstep(0.0, 0.34, body - wide * 0.55);
            blades = max(blades, in_);
            shine = max(shine, in_ * up / max(tip, 0.05) * (0.5 + 0.5 * h.y));
          }
          if (blades < 0.01) { return float4(0.0); }
          float3 c = plain(KIT tex0, tex2, v.px + float2(0.0, (0.35 - up) * v.size.y * 0.5), v.a, v.b, v.m.w, v.m.z);
          float3 light = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          c = c * (0.70 + 0.75 * shine);
          c = c * (1.0 + light * 1.1) + light * 0.05;
          float a = blades * v.color.a * smoothstep(1.0, 0.72, abs(v.uv.x)) * smoothstep(0.0, 0.10, up);
          return float4(c * a, a);
        END
        float4 hide(SHEET film, float2 at, float row) {
          float2 inside = smoothstep(float2(0.0), float2(2.0), at) * smoothstep(float2(0.0), float2(2.0), float2(640.0, 400.0) - at);
          float4 c = CRISP(film, float2(at.x / 640.0, (clamp(at.y, 0.5, 399.5) + row * 400.0) / 1200.0));
          return float4(c.rgb * c.rgb, 1.0) * (c.a * inside.x * inside.y);
        }
        float2 told(SHEET film, float2 at, float2 corner, float grain_, float2 most) {
          float2 p = clamp(at / grain_, float2(0.5), most - 0.5) + corner;
          return SAMPLE(film, p / float2(640.0, 1200.0)).rg * 2.0 - 1.0;
        }
        FRAG(fs_tiger)
          float2 here = v.uv * v.a.xy + float2(0.0, v.a.z);
          float2 ground = float2(320.0, 384.0);
          float2 first = ground + here * v.b.xy;
          float2 second = ground + here * v.b.zw;
          float share = v.a.w;
          float way = v.m.y;
          float2 goes = float2(0.0);
          if (way > 0.5) { goes = told(tex0, first, float2(320.0, 800.0), 4.0, float2(160.0, 100.0)); }
          if (way < -0.5) { goes = told(tex0, second, float2(320.0, 1000.0), 4.0, float2(160.0, 100.0)); }
          goes *= v.m.z * way;
          first -= goes * share;
          second += goes * (1.0 - share);
          float most = way == 0.0 ? share : smoothstep(0.15, 0.85, share);
          float4 skin = mix(hide(tex0, first, 0.0), hide(tex0, second, 1.0), most);
          if (skin.a < 0.004) { return float4(0.0); }
          float2 slope = mix(told(tex0, first, float2(0.0, 800.0), 2.0, float2(320.0, 200.0)) * float2(sign(v.b.x), 1.0),
                             told(tex0, second, float2(0.0, 1000.0), 2.0, float2(320.0, 200.0)) * float2(sign(v.b.z), 1.0), most);
          float3 n = normalize(float3(slope, sqrt(max(1.0 - dot(slope, slope), 0.02))));
          float3 base = skin.rgb / skin.a;
          base = max(mix(float3(luma(base)), base, 1.22), float3(0.0));
          float3 around = SAMPLE(tex1, v.px / u.screen.xy).rgb;
          float3 near = SAMPLE(tex1, (v.px + n.xy * abs(v.size.y) * 0.34) / u.screen.xy).rgb;
          float3 moon = normalize(float3((u.mood.xy - v.px) / u.screen.y, 0.30));
          float keyed = saturate(dot(n, moon) * 0.75 + 0.25);
          float up = saturate(0.5 - n.y * 0.5);
          float edge = pow(1.0 - n.z, 2.0);
          float down = smoothstep(-0.34, 0.0, here.y) * v.color.r;
          float3 lit = base * (u.ambient.rgb * (0.74 + 0.46 * up) + u.key.rgb * keyed * 0.62 + around * 0.40 + near * 1.05);
          lit = mix(lit, lit * float3(0.62, 0.86, 0.76), down * 0.75);
          float fuzz = saturate((1.0 - skin.a) * 1.4 + edge * 0.80);
          lit += (u.key.rgb * keyed * 0.62 * smoothstep(0.45, 0.95, up) + near * 0.70) * fuzz * (0.12 + base * 0.9);
          lit += float3(0.62, 0.90, 1.0) * v.color.g * (0.10 + 0.70 * edge + 0.18 * base);
          float top = max(max(lit.r, lit.g), max(lit.b, 0.001));
          float over = max(top - 0.62, 0.0);
          lit *= (top - over + 0.34 * (1.0 - exp(-over / 0.34))) / top;
          return float4(sqrt(saturate(lit)) * skin.a, skin.a) * v.color.a;
        END

        """#
}
