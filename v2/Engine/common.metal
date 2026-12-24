#include <metal_stdlib>
using namespace metal;
#define PI 3.14159265359
#define TAU 6.28318530718
struct Frame {
  float4x4 vp, ivp; float4 eye, right, up, fwd;
  float2 res; float t, dt; float aspect, seed, frame, pad;
  float4 p0, p1, p2, p3, p4, p5, p6, p7;
};
struct FSQ { float4 pos [[position]]; float2 uv; };   // uv: 0,0 = top-left
vertex FSQ fsq_vs(uint i [[vertex_id]]) { float2 p = float2((i << 1) & 2, i & 2); FSQ o; o.pos = float4(p * 2 - 1, 0, 1); o.uv = float2(p.x, 1 - p.y); return o; }

constexpr sampler s_lin(filter::linear, address::clamp_to_edge);
constexpr sampler s_rep(filter::linear, mip_filter::linear, address::repeat);

static inline float sat(float x) { return clamp(x, 0.0, 1.0); }
static inline float3 sat(float3 x) { return clamp(x, 0.0, 1.0); }
static inline float h11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
static inline float h21(float2 p) { float3 q = fract(float3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static inline float h31(float3 p) { p = fract(p * .1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
static inline float2 h22(float2 p) { float3 q = fract(float3(p.xyx) * float3(.1031, .1030, .0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
static inline float3 h33(float3 p) { p = fract(p * float3(.1031, .1030, .0973)); p += dot(p, p.yxz + 33.33); return fract((p.xxy + p.yxx) * p.zyx); }
static inline float3 h13(float p) { float3 q = fract(float3(p) * float3(.1031, .1030, .0973)); q += dot(q, q.yzx + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }
static inline float2x2 rot(float a) { float c = cos(a), s = sin(a); return float2x2(c, s, -s, c); }

static inline float vnoise(float3 p) {
  float3 i = floor(p), f = p - i; f = f * f * (3 - 2 * f);
  return mix(mix(mix(h31(i), h31(i + float3(1,0,0)), f.x), mix(h31(i + float3(0,1,0)), h31(i + float3(1,1,0)), f.x), f.y),
             mix(mix(h31(i + float3(0,0,1)), h31(i + float3(1,0,1)), f.x), mix(h31(i + float3(0,1,1)), h31(i + float3(1,1,1)), f.x), f.y), f.z);
}
static inline float fbm(float3 p, int n) { float a = .5, s = 0; for (int i = 0; i < n; i++) { s += a * vnoise(p); p = p.yzx * 2.03 + 17.3; a *= .5; } return s; }
// divergence-free flow from cheap crossed sines, layered twice
static inline float3 curl(float3 p) {
  float3 a = float3(sin(p.y * 1.1 + cos(p.z * .7)) + cos(p.z * 1.3), sin(p.z * 1.2 + cos(p.x * .8)) + cos(p.x * 1.1), sin(p.x * 1.0 + cos(p.y * .9)) + cos(p.y * 1.2));
  p = p.zxy * 2.17 + 4.1;
  float3 b = float3(sin(p.y + cos(p.z * .9)), sin(p.z + cos(p.x * .8)), sin(p.x + cos(p.y * 1.1)));
  return a * .6 + b * .4;
}
static inline float3 blackbody(float t) {   // t: 0 = dull ember, 1 = white, 2 = blue-white
  return max(float3(0), t < 1 ? mix(float3(1.0, .16, .015), float3(1.0, .82, .62), pow(max(t, 0.0), .9)) : mix(float3(1.0, .82, .62), float3(.52, .72, 1.25), sat(t - 1)));
}

// ------------------------------------------------------------------ bloom + grade
fragment float4 bloom_down(FSQ in [[stage_in]], texture2d<float> tx [[texture(0)]], constant float& first [[buffer(0)]]) {
  float2 d = 1.0 / float2(tx.get_width(), tx.get_height()), u = in.uv; float3 s = 0;
  #define TP(x, y, w) { float3 c = max(tx.sample(s_lin, u + d * float2(x, y)).rgb, 0.0); if (!all(isfinite(c))) c = 0; if (first > .5) { c = min(c, 60.0); } s += c * w; }
  TP(0, 0, .125) TP(-2, -2, .03125) TP(2, -2, .03125) TP(-2, 2, .03125) TP(2, 2, .03125)
  TP(0, -2, .0625) TP(0, 2, .0625) TP(-2, 0, .0625) TP(2, 0, .0625) TP(-1, -1, .125) TP(1, -1, .125) TP(-1, 1, .125) TP(1, 1, .125)
  return float4(s, 1);
}
fragment float4 bloom_up(FSQ in [[stage_in]], texture2d<float> tx [[texture(0)]], constant float& k [[buffer(0)]]) {
  float2 d = 1.0 / float2(tx.get_width(), tx.get_height()), u = in.uv; float3 s = tx.sample(s_lin, u).rgb * 4;
  s += (tx.sample(s_lin, u + d * float2(-1, 0)).rgb + tx.sample(s_lin, u + d * float2(1, 0)).rgb + tx.sample(s_lin, u + d * float2(0, -1)).rgb + tx.sample(s_lin, u + d * float2(0, 1)).rgb) * 2;
  s += tx.sample(s_lin, u + d * float2(-1, -1)).rgb + tx.sample(s_lin, u + d * float2(1, -1)).rgb + tx.sample(s_lin, u + d * float2(-1, 1)).rgb + tx.sample(s_lin, u + d * float2(1, 1)).rgb;
  return float4(s / 16 * k, 1);
}
struct Post { float2 outRes, srcRes; int hdr; float peak, exposure, bloom, sat, vig, ca, grain, t, fade, p0, p1; };
// Catmull-Rom in 5 taps: keeps upscaled frames crisp
static float3 crisp(texture2d<float> tx, float2 uv, float2 res) {
  float2 p = uv * res, c = floor(p - .5) + .5, f = p - c;
  float2 w0 = f * (-.5 + f * (1 - .5 * f)), w1 = 1 + f * f * (-2.5 + 1.5 * f), w2 = f * (.5 + f * (2 - 1.5 * f)), w3 = f * f * (-.5 + .5 * f);
  float2 w12 = w1 + w2, t12 = (c + w2 / w12) / res, t0 = (c - 1) / res, t3 = (c + 2) / res;
  float4 r = float4(tx.sample(s_lin, float2(t12.x, t0.y)).rgb, 1) * w12.x * w0.y + float4(tx.sample(s_lin, float2(t0.x, t12.y)).rgb, 1) * w0.x * w12.y
           + float4(tx.sample(s_lin, t12).rgb, 1) * w12.x * w12.y + float4(tx.sample(s_lin, float2(t3.x, t12.y)).rgb, 1) * w3.x * w12.y
           + float4(tx.sample(s_lin, float2(t12.x, t3.y)).rgb, 1) * w12.x * w3.y;
  return max(r.rgb / r.a, 0.0);
}
fragment float4 grade_fs(FSQ in [[stage_in]], constant Post& u [[buffer(0)]], texture2d<float> tx [[texture(0)]], texture2d<float> bl [[texture(1)]]) {
  float2 q = in.uv - .5; float r2 = dot(q, q);
  float3 c = crisp(tx, in.uv, u.srcRes);
  float2 ca = q * r2 * u.ca * 8;
  c.r = mix(c.r, tx.sample(s_lin, in.uv - ca).r, sat(u.ca * 400)); c.b = mix(c.b, tx.sample(s_lin, in.uv + ca).b, sat(u.ca * 400));
  c = mix(c, bl.sample(s_lin, in.uv).rgb * .3, u.bloom);
  c = max(c, 0.0) * u.exposure * (1 - u.vig * smoothstep(.1, .62, r2)) * u.fade;
  float L = dot(c, float3(.2126, .7152, .0722)); c = max(mix(float3(L), c, u.sat), 0.0);
  if (u.p0 > 0) {   // printed page: ink lines, flat tones and halftone dots in between
    float px = u.outRes.y / 900; float2 d = 1.15 * px / u.outRes; float g[9]; int k = 0; for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float3 q = tx.sample(s_lin, in.uv + d * float2(x, y)).rgb; g[k++] = log2(.02 + dot(q, float3(.3, .5, .2))); }
    float gx = g[2] + 2 * g[5] + g[8] - g[0] - 2 * g[3] - g[6], gy = g[6] + 2 * g[7] + g[8] - g[0] - 2 * g[1] - g[2], ed = length(float2(gx, gy));
    float P = sqrt(max(L, 1e-5)), lv = 4.5, b = floor(P * lv), f = fract(P * lv); float2 h = in.pos.xy / (6.5 * px); h = float2(h.x + h.y, h.x - h.y) * .7071; float r = length(fract(h) - .5), w = .7071 / (6.5 * px);
    float on = smoothstep(w, -w, r - .74 * f), q = (b + on) / lv; float3 flat_ = c / max(L, 1e-5) * q * q; if (P > 1.1) flat_ = mix(flat_, c, smoothstep(1.1, 1.5, P)); flat_ += float3(.006, .005, .014);
    c = mix(c, flat_ * (1 - .94 * smoothstep(1.7, 3.6, ed)), u.p0);
  }
  float n = (h21(in.pos.xy + fract(u.t) * 917.0) - .5) * u.grain;
  // shoulder: keep hue on the way up, then let very hot light burn towards white
  float pk = u.hdr ? u.peak / 120.0 : 1.0, m = max(max(c.r, c.g), max(c.b, 1e-5));
  float knee = u.hdr ? pk * .45 : .55, mm = m < knee ? m : knee + (pk - knee) * (1 - exp(-(m - knee) / (pk - knee)));
  float3 hue = c * (mm / m);
  float3 per = select(knee + (pk - knee) * (1 - exp(-(c - knee) / (pk - knee))), c, c < knee);
  c = mix(hue, per, .6);
  if (u.hdr) {
    float3 y = float3x3(float3(.6274, .0691, .0164), float3(.3293, .9195, .0880), float3(.0433, .0114, .8956)) * c;
    y = pow(max(y * 120.0 / 10000.0, 0.0), .1593017578125);
    y = pow((.8359375 + 18.8515625 * y) / (1 + 18.6875 * y), 78.84375);
    return float4(y + n * .35, 1);
  }
  c = select(1.055 * pow(max(c, 1e-6), 1 / 2.4) - .055, c * 12.92, c < .0031308);
  return float4(c + n, 1);
}
