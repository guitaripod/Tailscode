extension ColosseumShaders {
    /// Chance, noise, distances and the one curve from light to what a screen shows. `noise` and `fbm` are
    /// worked out, for what is painted once; `grain`, `cloud` and `wisp` are the same read
    /// off the sheet `fs_grit` painted, for what is drawn in every frame.
    static let common = #"""
        float wrap(float x, float y) { return x - y * floor(x / y); }
        float2 folded(float2 p) { return 1.0 - abs(1.0 - float2(wrap(p.x, 2.0), wrap(p.y, 2.0))); }
        float hash1(float2 p) {
          float3 q = fract(float3(p.x, p.y, p.x) * 0.1031);
          q += dot(q, q.yzx + 33.33);
          return fract((q.x + q.y) * q.z);
        }
        float2 hash2(float2 p) {
          float3 q = fract(float3(p.x, p.y, p.x) * float3(0.1031, 0.1030, 0.0973));
          q += dot(q, q.yzx + 33.33);
          return fract((q.xx + q.yz) * q.zy);
        }
        float noise(float2 p) {
          float2 i = floor(p);
          float2 f = fract(p);
          float2 s = f * f * (3.0 - 2.0 * f);
          return mix(mix(hash1(i), hash1(i + float2(1.0, 0.0)), s.x),
                     mix(hash1(i + float2(0.0, 1.0)), hash1(i + float2(1.0, 1.0)), s.x), s.y);
        }
        float fbm(float2 p) {
          float sum = 0.0;
          float reach = 0.5;
          for (int i = 0; i < 4; i++) {
            sum += noise(p) * reach;
            p = float2(p.x * 1.6 + p.y * 1.2, p.y * 1.6 - p.x * 1.2) + 7.7;
            reach *= 0.5;
          }
          return sum;
        }
        float grain(SHEET grit, float2 p) {
          float2 i = floor(p);
          float2 f = p - i;
          return SAMPLE(grit, (i - 256.0 * floor(i / 256.0) + f * f * (3.0 - 2.0 * f) + 0.5) / 257.0).r;
        }
        float cloud(SHEET grit, float2 p) {
          float sum = 0.0;
          float reach = 0.5;
          for (int i = 0; i < 4; i++) {
            sum += grain(grit, p) * reach;
            p = float2(p.x * 1.6 + p.y * 1.2, p.y * 1.6 - p.x * 1.2) + 7.7;
            reach *= 0.5;
          }
          return sum;
        }
        float wisp(SHEET grit, float2 p) {
          return grain(grit, p) * 0.64 + grain(grit, float2(p.x * 1.6 + p.y * 1.2, p.y * 1.6 - p.x * 1.2) * 1.15 + 7.7) * 0.36;
        }
        float3 cells(float2 p) {
          float2 i = floor(p);
          float2 f = fract(p);
          float first = 8.0;
          float second = 8.0;
          float id = 0.0;
          for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
              float2 g = float2(float(x), float(y));
              float2 o = hash2(i + g);
              float2 r = g + o - f;
              float d = dot(r, r);
              if (d < first) { second = first; first = d; id = o.x; }
              else if (d < second) { second = d; }
            }
          }
          return float3(sqrt(first), sqrt(second), id);
        }
        float box(float2 p, float2 half_size, float radius) {
          float2 q = abs(p) - half_size + radius;
          return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
        }
        float segment(float2 p, float2 a, float2 b) {
          float2 pa = p - a;
          float2 ba = b - a;
          float h = saturate(dot(pa, ba) / max(dot(ba, ba), 0.0001));
          return length(pa - ba * h);
        }
        float smax(float a, float b, float k) {
          float h = saturate(0.5 + 0.5 * (a - b) / k);
          return mix(b, a, h) + k * h * (1.0 - h);
        }
        float bell(float x, float w) { return exp(-(x * x) / (w * w)); }
        float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
        float3 tone(float3 c) { return c * (1.0 + c * 0.12) / (1.0 + c * 0.42); }
        float3 show(float3 c) { return sqrt(saturate(tone(c))); }
        float3 rainbow(float t) { return saturate(0.55 + 0.45 * cos(6.28318 * (t + float3(0.0, 0.33, 0.67)))); }
        float4 seen(WITH float3 at) {
          float4 p = float4(at, 1.0);
          return float4(dot(u.view[0], p), dot(u.view[1], p), dot(u.view[2], p), dot(u.view[3], p));
        }

        """#

    /// Where each program's corners go: a turned quad, a blade of grass bent by the wind and by any
    /// blow that lands near it, a leaf riding the same bend as its stem, a cloth hung from its top, and a cell of a
    /// character's net, whose four corners are where its pose puts them.
    static let corners = #"""
        VERT(vs_quad)
          float2 c = float2(float(vid & 1), float((vid >> 1) & 1)) * 2.0 - 1.0;
          float s = sin(q.m.x);
          float k = cos(q.m.x);
          float2 d = c * q.rect.zw * 0.5;
          float2 p = q.rect.xy + float2(d.x * k - d.y * s, d.x * s + d.y * k);
          v.uv = c;
          v.px = p;
          v.size = q.rect.zw;
          v.color = q.color;
          v.a = q.a;
          v.b = q.b;
          v.m = q.m;
          PLACE(p, u.screen.xy);
        DONE
        float gust(WITH float2 at, float phase) {
          float t = u.screen.w;
          float k = u.screen.z;
          float slow = sin(t * 0.9 + at.x * 0.006 / k + at.y * 0.004 / k) * 0.5 + 0.5;
          float sway = sin(t * 1.7 + at.x * 0.021 / k + phase) * 0.10 + sin(t * 3.9 + phase * 2.3 + at.x * 0.05 / k) * 0.035;
          float push = (0.05 + 0.16 * slow * slow + sway) * u.wind.y;
          for (int i = 0; i < 4; i++) {
            if (u.shock[i].w <= 0.0) { continue; }
            float2 d = at - u.shock[i].xy;
            float reach = length(d * float2(1.0, 1.6));
            float front = (reach - u.shock[i].z) / (46.0 * k);
            push += sign(d.x + 0.01) * u.shock[i].w * exp(-front * front) / (1.0 + reach / (420.0 * k));
          }
          return push;
        }
        VERT(vs_blade)
          float t = min(float(vid / 2) / 4.0, 1.0);
          float side = vid == 8 ? 0.0 : float(vid & 1) * 2.0 - 1.0;
          float age = u.screen.w - q.a.z;
          float grown = q.a.z > 0.0 ? mix(q.b.w, 1.0, 1.0 - pow(1.0 - saturate(age / 1.2), 3.0)) : 1.0;
          float4 lift = u.lift[int(q.b.x + 0.5)];
          grown *= lift.z;
          float tall = q.rect.z * grown;
          float push = q.m.x + gust(KIT q.rect.xy, q.m.z) * (1.15 - 0.4 * q.m.w);
          push = clamp(push, -1.25, 1.25);
          float2 p = q.rect.xy + float2(push * tall * t * t, -tall * t * (1.0 - 0.24 * push * push * t));
          float half_width = q.rect.w * (0.18 + 0.82 * pow(1.0 - t, 0.75)) + 0.75;
          p.x += side * half_width * min(lift.z * 3.0, 1.0);
          p += lift.xy;
          v.uv = float2(side * half_width, t);
          v.px = p;
          v.size = float2(q.rect.w, tall);
          v.color = q.color;
          v.a = q.a;
          v.b = q.b;
          v.m = q.m;
          PLACE(p, u.screen.xy);
        DONE
        VERT(vs_leaf)
          float2 c = float2(float(vid & 1) * 2.0 - 1.0, float((vid >> 1) & 1));
          float age = u.screen.w - q.a.z;
          float open = saturate(age / 1.5);
          float grown = mix(q.b.w, 1.0, 1.0 - pow(1.0 - open, 3.0)) + 0.16 * sin(open * 3.14159) * (1.0 - open);
          float4 lift = u.lift[int(q.a.w + 0.5)];
          grown *= lift.z;
          float share = q.a.y > 0.0 ? saturate(q.m.w / q.a.y) : 0.0;
          float push = q.a.x + gust(KIT q.rect.xy, q.m.z) * 0.62;
          float2 root = q.rect.xy + float2(push * q.a.y * share * share, -q.m.w * (1.0 - 0.24 * push * push * share)) * grown;
          float turn = q.m.x + push * share * 0.9 + sin(u.screen.w * 2.3 + q.m.z * 5.0) * 0.045 * u.wind.y;
          float s = sin(turn);
          float k = cos(turn);
          float2 d = float2(c.x * q.rect.w * 0.5, -(c.y * 1.08 - 0.04) * q.rect.z) * grown;
          float2 p = root + float2(d.x * k - d.y * s, d.x * s + d.y * k) + lift.xy;
          v.uv = float2(c.x, c.y * 1.08 - 0.04);
          v.px = p;
          v.size = q.rect.wz * grown;
          v.color = q.color;
          v.a = q.a;
          v.b = q.b;
          v.m = q.m;
          PLACE(p, u.screen.xy);
        DONE
        VERT(vs_cast)
          float2 p = vid < 2 ? (vid == 0 ? q.m.xy : q.m.zw) : (vid == 2 ? q.a.xy : q.a.zw);
          v.uv = mix(q.rect.xy, q.rect.zw, float2(float(vid & 1), float((vid >> 1) & 1)));
          v.px = p;
          v.size = float2(float(vid & 1), float((vid >> 1) & 1));
          v.color = q.color;
          v.a = q.a;
          v.b = q.b;
          v.m = q.m;
          PLACE(p, float2(1.0));
        DONE
        VERT(vs_carve)
          float2 p = vid < 2 ? (vid == 0 ? q.m.xy : q.m.zw) : (vid == 2 ? q.a.xy : q.a.zw);
          p = float2(p.x * 0.5 + 2.0 / 3.0, p.y * 0.5);
          v.uv = mix(q.rect.xy, q.rect.zw, float2(float(vid & 1), float((vid >> 1) & 1)));
          v.px = p;
          v.size = float2(float(vid & 1), float((vid >> 1) & 1));
          v.color = q.color;
          v.a = q.a;
          v.b = q.b;
          v.m = q.m;
          PLACE(p, float2(1.0));
        DONE
        VERT(vs_cloth)
          float t = float(vid / 2) / 12.0;
          float side = float(vid & 1) * 2.0 - 1.0;
          float push = gust(KIT q.rect.xy, q.m.z);
          float wave = sin(t * 5.4 - u.screen.w * 3.1 + q.m.z) * 0.075 * u.wind.y + push * 0.55 * t;
          float2 p = q.rect.xy + float2(side * q.rect.z * 0.5 * (1.0 - 0.06 * t) + wave * q.rect.z * t * 1.7, q.rect.w * t * (1.0 - 0.10 * push * push));
          v.uv = float2(side, t);
          v.px = p;
          v.size = q.rect.zw;
          v.color = q.color;
          v.a = q.a;
          v.b = q.b;
          v.m = q.m;
          PLACE(p, u.screen.xy);
        DONE

        """#
}
