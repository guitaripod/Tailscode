import Foundation

/// The programs the sheet of faces is drawn with. A corner is laid out as `FaceSheetCorner`, and what its fourth four
/// numbers mean is said by the first of them (`FaceSheetFrame.Stuff`).
enum FaceSheetShaders {
    static let source = #"""
        #include <metal_stdlib>
        using namespace metal;

        struct Corner { float2 at; float2 pin; float4 ink; float4 stuff; };
        struct Seen { float4 position [[position]]; float2 pin; float4 ink; float4 stuff; };

        static float4 place(float2 at, float2 size) { return float4(at.x / size.x * 2.0 - 1.0, 1.0 - at.y / size.y * 2.0, 0.0, 1.0); }

        vertex float4 face_count_vs(uint id [[vertex_id]], const device float2 *points [[buffer(0)]], constant float2 &size [[buffer(1)]]) {
          return place(points[id], size);
        }
        fragment float4 face_count_fs() { return float4(0.0); }

        vertex Seen face_vs(uint id [[vertex_id]], const device Corner *corners [[buffer(0)]], constant float2 &size [[buffer(1)]]) {
          const device Corner &c = corners[id];
          Seen v;
          v.position = place(c.at, size);
          v.pin = c.pin;
          v.ink = c.ink;
          v.stuff = c.stuff;
          return v;
        }

        fragment float4 face_ink_fs(Seen v [[stage_in]]) {
          float there = v.ink.a;
          if (v.stuff.x > 3.5) {
            float away = length(v.pin);
            there *= away < 0.45 ? mix(1.0, 0.4, away / 0.45) : mix(0.4, 0.0, saturate((away - 0.45) / 0.55));
          } else if (v.stuff.x > 2.5) {
            there *= saturate(v.stuff.y - length(v.pin));
          }
          return float4(v.ink.rgb * there, there);
        }

        fragment float4 face_page_fs(Seen v [[stage_in]], texture2d<float> page [[texture(0)]]) {
          constexpr sampler plain(filter::linear, address::clamp_to_edge);
          float4 c = page.sample(plain, v.pin);
          if (v.stuff.x > 1.5) {
            float heat = c.a * v.stuff.y;
            float there = pow(saturate(heat * 1.15), v.stuff.z);
            bool lamp = v.ink.a > 0.5;
            float hot = saturate((heat - (lamp ? 0.56 : 0.80)) / (lamp ? 0.46 : 0.30)) * (lamp ? 0.85 : 0.70);
            return float4(mix(v.ink.rgb, lamp ? float3(1.0, 0.94, 0.80) : float3(1.0), hot) * there, there);
          }
          return max(abs(v.stuff.y), abs(v.stuff.z)) > v.stuff.w ? float4(0.0) : c;
        }
        """#
}
