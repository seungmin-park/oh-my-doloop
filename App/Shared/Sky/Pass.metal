// 탑승권의 박과 종이 결.
#include <metal_stdlib>
using namespace metal;
static inline float h21(int2 p) { uint2 q = uint2(p) * uint2(1597334673u, 3812015801u); uint n = (q.x ^ q.y) * 1597334673u; n ^= n >> 15; return float(n >> 8) / 16777215.0; }
static inline float vn(float2 x) { int2 i = int2(floor(x)); float2 f = fract(x); f = f*f*(3.0-2.0*f);
    return mix(mix(h21(i), h21(i+int2(1,0)), f.x), mix(h21(i+int2(0,1)), h21(i+int2(1,1)), f.x), f.y); }

// 박: 글자나 도형을 채우는 ShapeStyle로 쓴다. tilt는 -1...1
static inline half4 foilColor(float2 p, float4 box, float2 tilt) {
    float2 uv = (p - box.xy) / max(box.w, 1.0);
    float sweep = uv.x * 0.55 + uv.y * 0.35 + tilt.x * 0.9 + tilt.y * 0.6;
    float wobble = vn(p * 0.035) * 0.22;
    float3 rainbow = 0.5 + 0.5 * cos(6.28318 * (sweep * 1.3 + wobble + float3(0.0, 0.33, 0.67)));
    float metal_ = 0.52 + 0.30 * cos(6.28318 * (sweep * 0.8 + wobble));         // 은박의 밝고 어두운 띠
    float3 c = mix(float3(metal_), rainbow * (0.45 + 0.75 * metal_), 0.42);
    float glint = exp(-pow((fract(sweep * 0.5) - 0.5) * 9.0, 2.0));
    c += glint * 0.55;
    float2 cell = floor(p / 1.5);
    float face = h21(int2(cell));                                                // 알갱이마다 다른 각도에서 반짝인다
    c += pow(max(0.0, 1.0 - abs(fract(face + sweep * 0.7) - 0.5) * 9.0), 3.0) * 0.28;
    return half4(half3(saturate(c)), 1.0h);
}
// 종이: 글자까지 그린 표 위에 얹는다
static inline half4 paperColor(float2 p, half4 color, float2 light) {
    if (color.a < 0.01h) return color;
    float2 g = p * 0.9;
    float a = vn(g) * 0.5 + vn(g * float2(0.35, 2.3) + 40.0) * 0.5;               // 결이 한쪽으로 누운 섬유
    float2 q = p + light * 0.8; float2 g2 = q * 0.9;
    float b = vn(g2) * 0.5 + vn(g2 * float2(0.35, 2.3) + 40.0) * 0.5;
    float relief = (a - b) * 0.10;                                                // 빛 쪽으로 기운 면이 밝다
    float grain = (h21(int2(p * 2.0)) - 0.5) * 0.030;
    return half4(color.rgb * half(1.0 + relief + grain), color.a);
}
[[ stitchable ]] half4 passFoil(float2 p, float4 box, float2 tilt) { return foilColor(p, box, tilt); }
[[ stitchable ]] half4 passPaper(float2 p, half4 color, float2 light) { return paperColor(p, color, light); }
