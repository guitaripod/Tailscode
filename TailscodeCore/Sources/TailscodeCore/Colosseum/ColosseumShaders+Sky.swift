extension ColosseumShaders {
    /// The bowl itself, looked into from the sand: the hour's own sky behind the terrarium's glass
    /// ribs, the ruined wall with its arches lit from inside, the seats and the crowd in them, the
    /// podium with its gates and the raked floor. Traced once for a size, a theme and an hour, at
    /// half the screen's own sharpness, and kept.
    static let sky = #"""
        float3 stars(float2 d, float density) {
          float2 g = d * 70.0;
          float2 i = floor(g);
          float2 o = hash2(i);
          float r = length(g - i - o * 0.8 - 0.1);
          float lit = step(1.0 - density, hash1(i + 3.1));
          float size = 0.03 + 0.06 * hash1(i + 9.7);
          return mix(float3(0.75, 0.85, 1.0), float3(1.0, 0.9, 0.78), hash1(i + 5.5)) * lit * bell(r, size) * (0.4 + 0.9 * hash1(i + 1.3));
        }
        float crown(float theta) {
          float jag = (floor(noise(float2(theta * 26.0, 2.0)) * 5.0) / 5.0 - 0.5) * 0.055 + (noise(float2(theta * 90.0, 5.0)) - 0.5) * 0.012;
          float tall = smoothstep(0.06, 0.1, theta + jag * 1.6);
          float mid = smoothstep(-0.42, -0.38, theta + jag * 1.2);
          return 0.70 + 0.16 * mid + 0.13 * tall + jag * (0.35 + 0.65 * (1.0 - tall));
        }
        float3 heavens(WITH float2 d, float2 px) {
          float up = saturate(-d.y * 0.9 + 0.15);
          float night = u.sky0.a;
          float3 color = mix(u.sky2.rgb, u.sky1.rgb, smoothstep(0.0, 0.42, up));
          color = mix(color, u.sky0.rgb, smoothstep(0.35, 0.95, up));
          float veil = fbm(float2(d.x * 2.2 + 3.0, -d.y * 3.4 - d.x * 0.9));
          float band = bell(-d.y - 0.62 - d.x * 0.32 + (veil - 0.5) * 0.5, 0.2);
          color += (u.violet.rgb * 0.5 + u.accent.rgb * 0.35) * band * veil * veil * 0.9 * night;
          color += (stars(d + 11.0, 0.10) + stars(d * 1.9 + 4.0, 0.07) * 0.6) * night * smoothstep(0.1, 0.5, up) * (0.6 + band);
          float cloud = smoothstep(0.50, 0.78, fbm(float2(d.x * 1.5 + 9.0, -d.y * 5.2 + d.x * 0.3)));
          color = mix(color, u.sky2.rgb * 1.15 + u.key.rgb * 0.16, cloud * (0.42 - 0.24 * night) * smoothstep(0.05, 0.4, up));
          float2 lamp = (px - u.mood.xy) / u.bowl.z * (0.047 / u.mood.z);
          float far = length(lamp);
          float disc = smoothstep(0.047, 0.0445, far);
          float2 n = lamp / 0.047;
          float round = sqrt(saturate(1.0 - dot(n, n)));
          float mare = smoothstep(0.40, 0.62, fbm(n * 1.5 + 3.0)) * 0.42 + smoothstep(0.52, 0.66, noise(n * 5.0 + 9.0)) * 0.10;
          float day = saturate(dot(float3(n, round), float3(-0.62, -0.42, 0.66)) * 1.35 + 0.10);
          float face = (0.30 + 0.30 * round) * (1.0 - mare) * day + 0.03;
          float3 moon = u.key.rgb * (disc * face * 1.5 + 0.17 * bell(far, 0.10) * (1.0 - disc) + 0.10 * bell(far, 0.36));
          float3 sun = u.key.rgb * (disc * 2.2 + 0.5 * bell(far, 0.09) + 0.26 * bell(far, 0.34) + 0.10 * bell(far, 0.9));
          color += mix(sun, moon, night);
          return color;
        }
        float ribs(float2 d) {
          float2 tri = float2(atan2(d.x, 1.0) * 5.2, (-d.y + 0.35) * 3.6);
          float a1 = abs(fract(tri.x + tri.y * 0.5) - 0.5);
          float a2 = abs(fract(tri.x - tri.y * 0.5) - 0.5);
          float a3 = abs(fract(tri.y) - 0.5);
          return max(max(smoothstep(0.016, 0.004, abs(a1 - 0.5)), smoothstep(0.016, 0.004, abs(a2 - 0.5))), smoothstep(0.018, 0.004, abs(a3 - 0.5)));
        }
        float3 bowl(WITH float2 p) {
          float2 d = (p - u.bowl.xy) / u.bowl.z;
          float X = d.x / 1.25;
          float Y = -d.y;
          float z0 = -0.62;
          float A = X * X + 1.0;
          float C = z0 * z0 - 1.0;
          float s = (-z0 + sqrt(max(z0 * z0 - A * C, 0.0))) / A;
          float hit = u.bowl.w + Y * s;
          float theta = atan2(X * s, z0 + s);
          float3 torch = u.torch.rgb;
          float3 keyed = u.key.rgb;
          float night = u.sky0.a;
          float2 ray = normalize(float2(X, 1.0));
          float rt = ray.x * cos(theta) - ray.y * sin(theta);
          float rn = max(ray.x * sin(theta) + ray.y * cos(theta), 0.12);
          float3 above = heavens(KIT d, p);
          above += mix(u.accent.rgb, keyed, 0.4) * ribs(d) * 0.075 * smoothstep(0.10, 0.5, saturate(Y * 0.9 + 0.15));
          float top = crown(theta);
          float3 color = above;
          if (hit < top && hit > 0.0) {
            float lit = saturate(sin(theta) * 0.62 + cos(theta) * 0.42);
            float2 wall = float2(theta, hit);
            float grain = fbm(wall * 55.0);
            float stain = fbm(float2(theta * 16.0, hit * 7.0));
            float3 base = u.stone.rgb * (0.62 + 0.5 * grain) * (0.72 + 0.5 * stain);
            float leafy = fbm(float2(theta * 74.0 + 3.0, hit * 46.0));
            float ivy = smoothstep(0.565, 0.61, fbm(float2(theta * 8.0, hit * 4.4 + 4.0)) + 0.10 * smoothstep(0.5, 0.95, hit) + (leafy - 0.47) * 0.62);
            base = mix(base, mix(u.grass0.rgb * 0.8, u.grass1.rgb, saturate(leafy * 2.6 - 0.85)) * (0.45 + 0.75 * leafy), ivy * 0.92);
            if (hit > 0.36) {
              float tier = min(floor((hit - 0.36) / 0.17), 3.0);
              float y = hit - 0.36 - tier * 0.17;
              float pitch = 0.074;
              float place = theta / pitch;
              float cell = floor(place + 0.5);
              float x = (place - cell) * pitch;
              float chance = hash1(float2(cell, tier + 4.0));
              float r = tier > 2.5 ? 0.012 : 0.0235;
              float spring = tier > 2.5 ? 0.075 : 0.082;
              float foot = tier > 2.5 ? 0.05 : 0.018;
              float hole = y < spring ? max(abs(x) - r, foot - y) : length(float2(x, y - spring)) - r;
              float broken = step(top - 0.05, hit) * step(0.5, chance);
              if (hole < 0.0) {
                float depth = 0.042;
                float ix = x + depth * rt / rn;
                float iy = y + depth * Y / rn / max(length(float2(X, 1.0)), 0.5);
                float inner = iy < spring ? max(abs(ix) - r, foot - iy) : length(float2(ix, iy - spring)) - r;
                float glow = step(0.42, chance) * (0.35 + 0.65 * hash1(float2(cell, tier + 17.0))) * (0.45 + 0.55 * night);
                if (inner < 0.0) {
                  float fall = saturate(1.0 - (iy - foot) / 0.1);
                  color = mix(u.sky1.rgb * 0.10, torch, glow * (0.10 + 0.62 * fall * fall));
                  if (tier > 0.5 && broken > 0.5) { color = above * 0.9; }
                } else {
                  color = base * (0.16 + 0.25 * lit) + torch * base * glow * 2.2 * saturate(1.0 - (y - foot) / 0.11);
                }
              } else {
                float trim = smoothstep(0.009, 0.006, hole) * smoothstep(0.002, 0.004, hole);
                float post = abs(abs(x) - pitch * 0.5);
                float column = saturate(1.0 - post / 0.0075);
                float turned = sqrt(saturate(1.0 - pow(1.0 - column, 2.0)));
                float ledge = smoothstep(0.142, 0.146, y) - smoothstep(0.160, 0.164, y);
                float under = smoothstep(0.118, 0.142, y) * (1.0 - smoothstep(0.142, 0.146, y));
                float block = smoothstep(0.0, 0.0018, abs(fract(hit / 0.0142) - 0.5) * 0.0142);
                float shade = (0.78 + 0.22 * block) * (1.0 - 0.45 * under) * (1.0 + 0.55 * ledge);
                shade *= mix(1.0, 0.7 + 0.6 * turned, step(0.001, column) * step(y, 0.142));
                shade *= 1.0 + 0.35 * trim;
                shade *= 1.0 - 0.35 * smoothstep(0.012, 0.0, hole) * (1.0 - trim);
                color = base * shade * (u.ambient.rgb + keyed * lit * 1.05);
                float side = hash1(float2(cell + step(0.0, x), tier + 31.0));
                float sconce = step(0.62, side) * bell(length(float2(post, (y - 0.075) * 0.8)), 0.021);
                color += base * torch * sconce * 2.6 * (0.35 + 0.65 * night);
              }
            } else if (hit > 0.105) {
              float row = (hit - 0.105) / 0.0232;
              float level = fract(row);
              float rowi = floor(row);
              float aisle = smoothstep(0.012, 0.006, abs(fract(theta / 0.23 + 0.5) - 0.5) * 0.23);
              float seat = 0.42 + 0.50 * smoothstep(0.82, 0.96, level) - 0.18 * smoothstep(0.25, 0.0, level);
              color = base * seat * (u.ambient.rgb * 0.9 + keyed * lit * 0.6);
              float spot = theta * 96.0 + hash1(float2(rowi, 2.0)) * 5.0;
              float who = hash1(float2(floor(spot), rowi));
              float mind = hash1(float2(floor(spot) + 7.0, rowi + 31.0));
              float2 body = float2((fract(spot) - 0.5 + (mind - 0.5) * 0.22) * 1.12, level - 0.06 * who);
              float torso = length((body - float2(0.0, 0.18)) / float2(0.40, 0.40)) - 1.0;
              float skull = length((body - float2(0.0, 0.70)) / float2(0.165, 0.17)) - 1.0;
              float arms = mind > 0.80 ? segment(float2(abs(body.x), body.y), float2(0.24, 0.40), float2(0.40, 0.92)) / 0.07 - 1.0 : 1.0;
              float3 garb = who < 0.22 ? float3(0.50, 0.10, 0.08) : (who < 0.42 ? float3(0.58, 0.44, 0.24) : (who < 0.60 ? float3(0.62, 0.57, 0.48) : (who < 0.80 ? float3(0.12, 0.22, 0.38) : float3(0.30, 0.14, 0.36))));
              float3 skin = mix(float3(0.62, 0.40, 0.27), float3(0.30, 0.17, 0.11), hash1(float2(mind * 91.0, rowi)));
              float full = noise(float2(theta * 5.0 + 2.0, rowi * 0.45));
              float there = step(0.04 + 0.42 * smoothstep(0.62, 0.25, full), hash1(float2(floor(spot) + 3.0, rowi + 57.0))) * (1.0 - aisle);
              float3 glowing = u.ambient.rgb * 1.05 + keyed * lit * 0.46 + torch * (0.09 + 0.20 * step(0.94, mind));
              color = mix(color, garb * glowing, smoothstep(0.22, -0.22, torso) * there);
              color = mix(color, skin * glowing * 1.25, smoothstep(0.30, -0.30, min(skull, arms)) * there);
              color += base * torch * 0.16 * smoothstep(0.36, 0.30, hit) * (0.6 + 0.4 * sin(theta * 13.0));
              color *= 1.0 + 0.25 * aisle;
            } else {
              float panel = smoothstep(0.0, 0.003, abs(fract(theta / 0.115) - 0.5) * 0.115);
              float cap = smoothstep(0.088, 0.092, hit);
              float gx = abs(fract(theta / 0.46 + 0.5) - 0.5) * 0.46;
              float gate = hit < 0.045 ? gx - 0.03 : length(float2(gx, hit - 0.045)) - 0.03;
              color = base * (0.8 + 0.2 * panel) * (1.0 + 0.6 * cap) * (u.ambient.rgb + keyed * lit * 0.8);
              color += base * torch * bell(gx - 0.05, 0.05) * bell(hit - 0.055, 0.05) * 1.7;
              if (gate < 0.0) {
                float bars = smoothstep(0.0012, 0.0022, abs(fract(gx / 0.011) - 0.5) * 0.011) * smoothstep(0.0012, 0.0022, abs(fract(hit / 0.013) - 0.5) * 0.013);
                color = mix(float3(0.004), torch * 0.36 * saturate(1.0 - hit / 0.085), bars);
              }
            }
            float far = saturate((s - 1.0) * 1.2);
            float haze = 0.20 * far + 0.34 * exp(-hit * 7.0);
            color = mix(color, u.sky2.rgb * 0.75 + torch * 0.05, haze * 0.7);
          } else if (hit <= 0.0) {
            float f = -u.bowl.w / min(Y, -0.0001);
            float2 at = float2(X * f, z0 + f);
            float rho = length(at);
            float grain = fbm(at * 26.0);
            float rake = sin(rho * 130.0 + fbm(at * 5.0) * 7.0) * 0.5 + 0.5;
            float3 dirt = u.sand.rgb * (0.55 + 0.6 * grain) * (0.86 + 0.14 * rake);
            dirt *= 1.0 - 0.35 * smoothstep(0.02, 0.0, abs(rho - 0.42)) - 0.25 * smoothstep(0.012, 0.0, abs(rho - 0.7));
            float around = atan2(at.x, at.y);
            float pool = bell(rho - 0.94, 0.16) * (0.45 + 0.55 * bell(abs(fract(around / 0.46 + 0.5) - 0.5) * 0.46, 0.10));
            color = dirt * (u.ambient.rgb * 1.0 + keyed * (0.42 + 0.40 * bell(rho, 0.7)) + torch * (0.85 * pool + 0.06));
            color = mix(color, u.sky2.rgb * 0.6, 0.30 * smoothstep(0.5, 1.4, f));
          }
          return color;
        }
        FRAG(fs_sky)
          float3 sum = float3(0.0);
          float2 wide = v.b.x > 0.0 ? v.b.xy : u.screen.xy * v.a.w;
          for (int i = 0; i < 8; i++) {
            float turn = float(i) * 2.399963;
            float reach = sqrt((float(i) + 0.5) / 8.0) * v.a.x;
            sum += bowl(KIT v.a.yz + (v.uv * 0.5 + 0.5) * wide + float2(cos(turn), sin(turn)) * reach);
          }
          float3 color = sum / 8.0;
          float2 edge = v.uv * 0.5;
          color *= 1.0 - 0.55 * smoothstep(0.25, 0.85, length(edge * float2(0.95, 1.05))) * step(v.b.x, 0.0);
          color = show(color * v.m.z);
          color += (hash1(v.px + 0.5) - 0.5) / 255.0;
          return float4(color, 1.0);
        END

        """#

    /// The islands: a slab of broken rock with a dark glass plate let into its face for the words,
    /// moss creeping down from the lawn on top, and the slopes a light needs to rake across it.
    static let isle = #"""
        float isle_edge(float2 p, float2 size, float k, float seed) {
          float2 q = p / k;
          float wobble = (fbm(float2(q.x * 0.03 + seed, q.y * 0.045 - seed)) - 0.47) * 15.0 + (noise(q * 0.21 + seed) - 0.5) * 2.6;
          float low = saturate(p.y / size.y);
          float side = abs(p.x - size.x * 0.5) - size.x * 0.5 - (wobble - 1.0) * k + 7.0 * k * smoothstep(0.35, 1.0, low);
          float hang = noise(float2(q.x * 0.062 + seed * 3.0, seed));
          float fang = noise(float2(q.x * 0.021 + seed * 5.0, seed + 2.0));
          float root = (1.5 + 22.0 * hang * hang * hang + 14.0 * fang * fang * hang + (noise(float2(q.x * 0.35, seed)) - 0.5) * 3.5) * k;
          float mid = 1.0 - pow(abs(2.0 * p.x / size.x - 1.0), 3.0);
          float base = p.y - size.y - root * (0.30 + 0.70 * mid);
          return smax(smax(side, base, 18.0 * k), -p.y - 3.0 * k, 5.0 * k);
        }
        float isle_plate(float2 p, float2 size, float k) {
          float2 low = float2(12.0, 17.0) * k;
          float2 high = size - float2(12.0, 9.0) * k;
          return box(p - (low + high) * 0.5, (high - low) * 0.5, 13.0 * k);
        }
        float isle_height(float2 p, float2 size, float k, float seed) {
          float2 q = p / k;
          float edge = isle_edge(p, size, k, seed);
          float plate = isle_plate(p, size, k);
          float swell = sqrt(saturate(-edge / (13.0 * k))) * 11.0;
          float3 crack = cells(q * float2(0.055, 0.075) + fbm(q * 0.05 + seed) * 0.9 + seed);
          float split = smoothstep(0.0, 0.11, crack.y - crack.x);
          float rough = fbm(q * 0.13 + seed * 2.0) * 5.0 + noise(q * 0.6) * 0.8;
          float rock = swell + rough - (1.0 - split) * 3.2 + crack.z * 2.6;
          float lip = smoothstep(0.0, 5.5 * k, plate);
          rock = mix(3.0, rock, lip) + 2.6 * bell(plate - 2.6 * k, 1.7 * k);
          return rock * k;
        }
        float lawn_back(float x, float width, float lawn) {
          float e = saturate(1.0 - pow(abs(2.0 * x / width - 1.0), 7.0));
          return -lawn * pow(e, 0.42);
        }
        float fringe(float x, float k, float seed) {
          float a = noise(float2(x / (2.6 * k), seed));
          float b = noise(float2(x / (15.0 * k), seed + 7.0));
          return (2.0 + 5.0 * a * a + 11.0 * b * b * b) * k;
        }
        FRAG(fs_isle)
          float k = v.a.x;
          float lawn = v.a.y;
          float seed = v.a.w;
          float2 size = v.color.zw;
          float2 p = v.px - v.color.xy;
          float2 q = p / k;
          float edge = isle_edge(p, size, k, seed);
          float plate = isle_plate(p, size, k);
          float body = saturate(0.5 - edge / max(k, 1.0));
          float h = isle_height(p, size, k, seed);
          float e = max(k * 0.9, 1.0);
          float hx = isle_height(p + float2(e, 0.0), size, k, seed) - h;
          float hy = isle_height(p + float2(0.0, e), size, k, seed) - h;
          float3 n = normalize(float3(-hx / e, -hy / e, 0.95));
          float3 sun = normalize(float3(-0.55, -0.78, 0.55));
          float diff = saturate(dot(n, sun));
          float fill = 0.5 + 0.5 * dot(n, float3(0.2, -0.85, 0.45));
          float strata = fbm(float2(q.x * 0.012 + seed, q.y * 0.11 + fbm(q * 0.03 + seed) * 2.4));
          float3 crack = cells(q * float2(0.055, 0.075) + fbm(q * 0.05 + seed) * 0.9 + seed);
          float3 rock = mix(u.soil.rgb, u.stone.rgb * 0.62, smoothstep(0.35, 0.68, strata)) * (0.72 + 0.5 * crack.z);
          float hollow = smoothstep(-2.0 * k, 11.0 * k, h);
          float drip = fringe(p.x, k, seed) + 15.0 * k * pow(noise(float2(q.x * 0.045, seed + 3.0)), 2.0);
          float moss = smoothstep(drip + 7.0 * k, drip - 3.0 * k, p.y) * smoothstep(0.30, 0.62, fbm(q * 0.22 + seed) + 0.25);
          moss = max(moss, smoothstep(0.45, 0.8, -n.y) * smoothstep(0.52, 0.7, fbm(q * 0.09 + 9.0 + seed)) * 0.85);
          float3 green = mix(u.grass0.rgb, u.grass1.rgb * 0.8, saturate(noise(q * 0.8) * 0.7 + diff * 0.5));
          float3 albedo = mix(rock, green, moss);
          float gem = smoothstep(0.86, 0.9, crack.z) * smoothstep(0.16, 0.24, crack.y - crack.x);
          float3 color = albedo * (u.ambient.rgb * (0.7 + 1.1 * fill) + u.key.rgb * diff * 1.05) * hollow;
          color += u.accent.rgb * gem * (0.10 + 0.55 * pow(diff, 3.0)) * (1.0 - moss);
          color *= 0.80 + 0.20 * smoothstep(size.y * 1.05, size.y * 0.1, p.y);
          float alpha = body;
          float inside = saturate(0.5 - plate / max(k * 0.8, 1.0));
          float2 g = (p - float2(12.0, 17.0) * k) / (size - float2(24.0, 26.0) * k);
          float3 glass = u.glass.rgb * (1.35 - 0.65 * g.y);
          float sheen = smoothstep(0.0, 0.004, sin((g.x * 1.1 + g.y * 0.42 - 0.18) * 5.2) - 0.86) * (1.0 - g.y);
          glass += u.key.rgb * sheen * 0.006;
          glass += u.key.rgb * 0.05 * bell(plate + 1.6 * k, 1.3 * k) * saturate(0.75 - g.y);
          glass *= 1.0 - 0.55 * smoothstep(-9.0 * k, 0.0, plate) * smoothstep(0.65, 0.0, g.y);
          color = mix(color, glass, inside);
          float back = lawn_back(p.x, size.x, lawn);
          float front = fringe(p.x, k, seed);
          float tuft = (noise(float2(p.x / (1.7 * k), seed + 2.0)) - 0.35) * 3.2 * k;
          float sod = saturate((p.y - back + tuft) / max(k, 1.0)) * saturate((front - p.y) / max(1.2 * k, 1.0));
          sod *= saturate((size.x * 0.5 + 3.0 * k - abs(p.x - size.x * 0.5)) / (3.0 * k));
          float depth = saturate((p.y - back) / max(front - back, 1.0));
          float blade = noise(float2(q.x * 0.9, q.y * 0.22 + seed)) * 0.6 + noise(float2(q.x * 0.33 + 4.0, q.y * 0.4)) * 0.4;
          float drift = fbm(float2(q.x * 0.028, q.y * 0.10) + seed * 5.0);
          float3 turf = mix(u.grass0.rgb, u.grass1.rgb, saturate(blade * 0.75 + drift * 0.55 - 0.12)) * (0.62 + 0.62 * depth);
          float2 ring = (p - float2(v.a.z, back * 0.44)) / float2(56.0 * k, max(lawn * 0.40, 1.0));
          float worn = length(ring) + (fbm(q * 0.13 + seed) - 0.5) * 0.42;
          float sandy = smoothstep(1.0, 0.72, worn);
          float3 dirt = u.sand.rgb * (0.62 + 0.55 * noise(q * float2(0.5, 1.1))) * (0.8 + 0.3 * depth);
          turf = mix(turf, dirt, sandy * 0.88);
          turf *= 1.0 - 0.32 * bell(worn - 1.0, 0.09);
          float3 lit = turf * (u.ambient.rgb * 1.7 + u.key.rgb * (0.75 + 0.35 * depth));
          lit += turf * u.key.rgb * 0.9 * smoothstep(0.72, 0.98, depth) * blade;
          color = mix(color, lit, sod);
          alpha = max(alpha, sod);
          color = show(color * v.m.z);
          color += (hash1(v.px + 0.5) - 0.5) / 255.0;
          return float4(color * alpha, alpha);
        END
        FRAG(fs_relief)
          float k = v.a.x;
          float2 size = v.color.zw;
          float2 p = v.px - v.color.xy;
          float h = isle_height(p, size, k, v.a.w);
          float e = max(k, 1.0);
          float hx = isle_height(p + float2(e, 0.0), size, k, v.a.w) - h;
          float hy = isle_height(p + float2(0.0, e), size, k, v.a.w) - h;
          float3 n = normalize(float3(-hx / e, -hy / e, 1.0));
          float back = lawn_back(p.x, size.x, v.a.y);
          float front = fringe(p.x, k, v.a.w);
          float sod = saturate((p.y - back) / k + 0.5) * saturate((front - p.y) / k + 0.5);
          n = mix(n, float3(0.0, -0.75, 0.66), sod);
          float plate = isle_plate(p, size, k);
          float shine = saturate(0.5 - plate / k) * (1.0 - sod);
          return float4(n.xy * 0.5 + 0.5, shine, saturate(0.5 - plate / (22.0 * k)));
        END

        """#
}
