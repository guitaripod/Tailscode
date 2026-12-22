extension ColosseumShaders {
    /// Where a figure's corners go: each is held by up to four bones, whose rows already take it from its
    /// own small box to the arena. A figure that is not quite solid ripples along its own skin.
    static let bodies = #"""
        BODY(vs_body)
          p += n * d.b.z * (sin(p.y * 11.0 + d.b.w * 2.7 + p.x * 5.0) + 0.6 * sin(p.z * 17.0 - d.b.w * 4.1 + p.y * 6.0));
          int base = int(d.m.x + 0.5);
          float4 x = float4(0.0);
          float4 y = float4(0.0);
          float4 z = float4(0.0);
          for (int i = 0; i < 4; i++) {
            int bone = base + id[i] * 3;
            x += bones[bone] * w[i];
            y += bones[bone + 1] * w[i];
            z += bones[bone + 2] * w[i];
          }
          float4 whole = float4(p, 1.0);
          float3 at = float3(dot(x, whole), dot(y, whole), dot(z, whole));
          v.uv = uv;
          v.at = at;
          v.r0 = x.xyz;
          v.r1 = y.xyz;
          v.r2 = z.xyz;
          float4 q = seen(KIT at);
          q = float4(q.xy * d.a.xy + d.a.zw * q.w, q.zw);
          STAND(q);
        DONE
        BODY(vs_shadow)
          int base = int(d.m.x + 0.5);
          float4 whole = float4(p, 1.0);
          float3 at = float3(0.0);
          for (int i = 0; i < 4; i++) {
            int bone = base + id[i] * 3;
            at += float3(dot(bones[bone], whole), dot(bones[bone + 1], whole), dot(bones[bone + 2], whole)) * w[i];
          }
          float tall = max(at.y, 0.0);
          v.uv = uv;
          v.at = at;
          v.r0 = n;
          v.r1 = n;
          v.r2 = n;
          float2 falls = (at.xz - u.sun.xz * (tall / max(u.sun.y, 0.25)) - u.dusk.xy) * u.dusk.zw;
          LAY(falls);
        DONE

        """#

    /// What a figure is made of, lit: a painted colour, the way its skin faces as painted for a figure at
    /// rest and turned by the same bones, how much of the sky each spot sees, how rough and how much metal
    /// it is, and what glows of it.
    static let skins = #"""
        float3 mirrored(WITH float3 r, float rough) {
          float up = smoothstep(-0.12 - rough * 0.7, 0.12 + rough * 0.7, r.y);
          float3 above = mix(u.sky2.rgb * 1.5, u.sky0.rgb * 0.9 + u.sky1.rgb * 0.4, saturate(r.y * 1.1));
          float3 c = mix(u.pit[0].rgb * (u.ambient.rgb * 0.5 + 0.06), above, up);
          c += u.torch.rgb * bell(r.y - 0.05, 0.10 + rough * 0.4) * (0.55 + 0.45 * cos(atan2(r.x, r.z) * 9.0) * (1.0 - rough));
          return c + u.key.rgb * bell(length(r - u.sun.xyz), 0.16 + rough * 0.7) * (1.4 - rough);
        }
        SKIN(fs_boss)
          float3 paint = FINE(tex0, v.uv).rgb;
          float4 stuff = FINE(tex2, v.uv);
          float3 n = FINE(tex1, v.uv).xyz * 2.0 - 1.0;
          n = normalize(float3(dot(v.r0, n), dot(v.r1, n), dot(v.r2, n)));
          float3 look = normalize(u.eye.xyz - v.at);
          float3 base = paint * paint;
          float ao = stuff.r;
          float rough = max(stuff.g, 0.16);
          float metal = stuff.b;
          float facing = saturate(dot(n, look));
          float graze = 1.0 - facing;
          float key = saturate(dot(n, u.sun.xyz) * 0.86 + 0.14) * u.sun.w;
          float3 ambient = mix(u.pit[0].rgb * 0.55 + u.ambient.rgb * 0.35, u.ambient.rgb * 1.3 + u.sky1.rgb * 0.35, n.y * 0.5 + 0.5);
          float deep = ao * ao * 0.75 + ao * 0.25;
          float3 half_way = normalize(u.sun.xyz + look);
          float tight = 2.0 / (rough * rough * rough * rough + 0.004);
          float shine = pow(saturate(dot(n, half_way)), tight) * (tight + 8.0) * 0.028 * key;
          float3 plain = mix(float3(0.045), base * 1.1 + 0.03, metal);
          float3 gleam = plain + (1.0 - plain) * pow(graze, 5.0) * (1.0 - rough) * 0.8;
          float3 c = base * (1.0 - metal * 0.62) * (ambient * deep + u.key.rgb * key * (0.35 + 0.65 * ao));
          c += (u.key.rgb * shine + mirrored(KIT reflect(-look, n), rough) * 0.9) * gleam * deep;
          for (int i = 0; i < 4; i++) {
            if (u.tint[i].w <= 0.0) { continue; }
            float3 to = u.spot[i].xyz - v.at;
            float far = dot(to, to);
            float3 toward = to / sqrt(far + 0.0001);
            float falls = u.tint[i].w / (1.0 + far * u.spot[i].w);
            float wraps = saturate(dot(n, toward) * 0.75 + 0.25);
            float sharp = pow(saturate(dot(n, normalize(toward + look))), 18.0) * (1.0 - rough);
            c += u.tint[i].rgb * falls * (base * wraps + gleam * sharp * 2.0) * (0.4 + 0.6 * ao);
          }
          float back = saturate(0.45 + n.y * 0.55 - n.z * 0.25);
          c += u.pit[2].rgb * u.pit[2].w * d.m.z * pow(graze, 2.4) * back * (0.35 + 0.65 * ao) * (0.35 + base);
          float glow = stuff.a;
          c += base * glow * d.b.x;
          c = mix(c, u.sky2.rgb * 0.8, d.m.w);
          c += d.color.rgb * d.color.a * (0.12 + 0.88 * pow(graze, 1.6)) * (0.35 + 0.65 * ao);
          return float4(show(c), 1.0);
        END
        SKIN(fs_ember)
          float3 paint = FINE(tex0, v.uv).rgb;
          float glow = FINE(tex2, v.uv).a;
          return float4(paint * paint * glow * d.b.x + d.color.rgb * d.color.a * 0.22, 1.0);
        END
        SKIN(fs_shadow)
          return float4(1.0, saturate(v.at.y * 0.2), 0.0, 1.0);
        END

        """#
}
