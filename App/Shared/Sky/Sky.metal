// 구름 바다 위의 하늘. 낮은 해상도로 그려 화면에서 늘린다(SkyView.swift).
#include <metal_stdlib>
using namespace metal;

// ---- 잡음 -------------------------------------------------------------
static inline float hash31(int3 p) {                 // 정수 해시. sin 해시와 달리 좌표가 커져도 무너지지 않는다
    uint3 q = uint3(p) * uint3(1597334673u, 3812015801u, 2798796415u);
    uint n = (q.x ^ q.y ^ q.z) * 1597334673u;
    n ^= n >> 15;
    return float(n >> 8) * (1.0 / 16777215.0);
}
static inline float vnoise(float3 x) {
    int3 i = int3(floor(x));
    float3 f = x - float3(i);
    f = f * f * (3.0 - 2.0 * f);
    float a = mix(mix(hash31(i), hash31(i + int3(1,0,0)), f.x), mix(hash31(i + int3(0,1,0)), hash31(i + int3(1,1,0)), f.x), f.y);
    float b = mix(mix(hash31(i + int3(0,0,1)), hash31(i + int3(1,0,1)), f.x), mix(hash31(i + int3(0,1,1)), hash31(i + int3(1,1,1)), f.x), f.y);
    return mix(a, b, f.z);
}
constant float3x3 kTurn = float3x3(float3(0.00, 0.80, 0.60), float3(-0.80, 0.36, -0.48), float3(-0.60, -0.48, 0.64));
static inline float fbm(float3 p, int octaves) {     // 0...1
    float sum = 0.0, amp = 0.5, norm = 0.0;
    for (int i = 0; i < octaves; i++) { sum += amp * vnoise(p); norm += amp; amp *= 0.5; p = kTurn * p * 2.02; }
    return sum / norm;
}
static inline float ign(float2 px) { return fract(52.9829189 * fract(dot(px, float2(0.06711056, 0.00583715)))); }

// ---- 하늘 색. 해 고도에 맞는 색은 앱(Theme.Sky)이 골라 넘긴다 -------------
struct Sky { float3 zenith, mid, horizon, sun, cloudLit, cloudShade; };
static inline float phaseHG(float c, float g) { float g2 = g * g; return (1.0 - g2) / (4.0 * M_PI_F * pow(1.0 + g2 - 2.0 * g * c, 1.5)); }

static inline float3 skyColor(float3 rd, float3 sun, Sky k, float elev) {
    float h = max(rd.y, 0.0);
    float3 c = mix(k.horizon, k.mid, 1.0 - exp(-h * 9.0));
    c = mix(c, k.zenith, 1.0 - exp(-h * 2.2));
    float m = max(dot(rd, sun), 0.0);
    float low = 1.0 - smoothstep(0.0, 25.0, elev);
    c += k.sun * (0.55 * pow(m, 6.0) * low * exp(-h * 5.0) + 0.30 * pow(m, 48.0) + 0.6 * pow(m, 900.0));
    return c;
}
static inline float stars(float3 rd, float elev) {
    float night = 1.0 - smoothstep(-14.0, -6.0, elev);
    if (night <= 0.0 || rd.y < 0.02) return 0.0;
    float2 q = rd.xy / rd.z * 46.0;
    float2 id = floor(q), f = fract(q) - 0.5;
    float r = hash31(int3(int2(id), 7));
    float2 o = float2(hash31(int3(int2(id), 11)), hash31(int3(int2(id), 13))) - 0.5;
    float mag = pow(hash31(int3(int2(id), 17)), 6.0);
    float d = length(f - o * 0.7);
    return step(0.72, r) * (0.12 + mag) * smoothstep(0.075, 0.0, d) * night * smoothstep(0.02, 0.25, rd.y);
}

// ---- 구름 바다: 눈높이 아래의 얇은 층을 짧게 행진한다 ----------------------
constant float kTop = -0.75, kBottom = -1.55;
static inline float cloudDensity(float3 p, float cover, int octaves) {
    float h = (p.y - kBottom) / (kTop - kBottom);          // 0 바닥, 1 꼭대기
    if (h < 0.0 || h > 1.0) return 0.0;
    float big = vnoise(float3(p.x * 0.22, 3.7, p.z * 0.22));   // 큰 덩어리의 있고 없음
    float n = fbm(p * float3(0.95, 1.35, 0.95), octaves);
    float shape = smoothstep(0.0, 0.18, h) * (1.0 - smoothstep(0.35, 1.0, h) * 0.75);
    float d = n * shape - mix(0.52, 0.22, saturate(cover + (big - 0.5) * 0.9));
    return saturate(d * 4.8);
}
static inline float4 cloudSea(float3 ro, float3 rd, float3 sun, Sky k, float elev, float cover, float jitter, int steps) {
    if (rd.y > -0.012) return float4(0.0);
    float t0 = (kTop - ro.y) / rd.y, t1 = min((kBottom - ro.y) / rd.y, t0 + 5.0);
    float dt = (t1 - t0) / float(steps);
    float t = t0 + dt * jitter;
    float T = 1.0; float3 L = float3(0.0);
    float c = dot(rd, sun);
    float phase = mix(phaseHG(c, 0.65), phaseHG(c, -0.15), 0.55) * 4.0 * M_PI_F;
    float far = 0.0;
    for (int i = 0; i < steps && T > 0.02; i++, t += dt) {
        float3 p = ro + rd * t;
        int oct = t < 6.0 ? 4 : 3;
        float d = cloudDensity(p, cover, oct);
        if (d <= 0.001) continue;
        float s = cloudDensity(p + sun * 0.16, cover, 2) + cloudDensity(p + sun * 0.42, cover, 2) * 1.6;
        float beer = exp(-s * 1.5);
        float h = saturate((p.y - kBottom) / (kTop - kBottom));
        float3 light = k.cloudLit * beer * (0.55 + 0.45 * phase) * 1.15 + k.cloudShade * (0.22 + 0.62 * h * h);
        float a = 1.0 - exp(-d * dt * 9.0);                // 구간 안에서 적분한 감쇠. 걸음 수가 바뀌어도 밝기가 같다
        L += T * a * light; far += T * a * t; T *= 1.0 - a;
    }
    float alpha = 1.0 - T;
    if (alpha < 0.002) return float4(0.0);
    float dist = far / alpha;
    float3 haze = skyColor(normalize(float3(rd.x, 0.0, rd.z)), sun, k, elev);
    float f = 1.0 - exp(-dist * dist * 0.0045);
    return float4(mix(L, haze * alpha, f), alpha);
}
static inline float3 tone(float3 x) { x *= 1.05; return saturate((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14)); }

struct Scene { float elev, azimuth, cover, travel; int steps; };
static inline float3 outside(float2 uv, float2 px, Scene s, Sky k) {       // uv: 세로 -1...1
    float3 rd = normalize(float3(uv.x * 0.62, uv.y * 0.62 - 0.12, 1.0));
    float e = s.elev * M_PI_F / 180.0, az = s.azimuth * M_PI_F / 180.0;
    float3 sun = normalize(float3(sin(az) * cos(e), sin(e), cos(az) * cos(e)));
    float3 col = skyColor(rd, sun, k, s.elev);
    col += stars(rd, s.elev);
    // 높은 새털구름: 한 장
    if (rd.y > 0.0) {
        col += k.sun * 14.0 * smoothstep(0.99985, 0.99993, dot(rd, sun)) * smoothstep(0.0, 0.004, rd.y);
        float2 q = rd.xz / rd.y * 0.35 + float2(s.travel * 0.02, 0.0);
        float w = fbm(float3(q * 0.7, 9.0), 2);
        float ci = fbm(float3(q.x * 0.55 + w * 1.6, q.y * 2.6 + w, 2.0), 4);
        col = mix(col, k.cloudLit * 0.95, smoothstep(0.52, 0.86, ci) * 0.42 * smoothstep(0.02, 0.22, rd.y));
    } else {
        float3 sea = mix(k.mid, k.zenith, 0.55) * 0.42 + k.horizon * 0.05;   // 구름 사이로 보이는 바다
        float hz = exp(rd.y * 14.0);
        col = mix(sea, skyColor(normalize(float3(rd.x, 0.0, rd.z)), sun, k, s.elev), hz);
    }
    float4 cl = cloudSea(float3(s.travel, 0.0, 0.0), rd, sun, k, s.elev, s.cover, 0.3 + 0.4 * ign(px), s.steps);
    col = col * (1.0 - cl.a) + cl.rgb;
    return col;
}

// ---- 화면 하나를 덮는 삼각형 ----------------------------------------------
struct SkyUniforms {
    float4 size;      // 너비, 높이, 지평선을 올리는 정도, 걸음 수
    float4 light;     // 해 고도, 해 방위(보는 쪽이 0), 구름 양, 날아온 거리
    float4 zenith, mid, horizon, sun, cloudLit, cloudShade;   // 선형 색
};

vertex float4 skyVertex(uint id [[vertex_id]]) {
    return float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0.0, 1.0);
}

fragment float4 skyFragment(float4 position [[position]], constant SkyUniforms &u [[buffer(0)]]) {
    float2 size = u.size.xy;
    float2 uv = (position.xy - 0.5 * size) / (0.5 * size.y);
    uv.y = -uv.y - u.size.z;
    Scene s{u.light.x, u.light.y, u.light.z, u.light.w, int(u.size.w)};
    Sky k{u.zenith.rgb, u.mid.rgb, u.horizon.rgb, u.sun.rgb, u.cloudLit.rgb, u.cloudShade.rgb};
    float3 color = pow(tone(outside(uv, position.xy, s, k)), 1.0 / 2.2);
    return float4(color + (ign(position.xy + 17.0) - 0.5) / 255.0 * 1.5, 1.0);   // 띠가 지지 않게 아주 옅은 점을 흩는다
}
