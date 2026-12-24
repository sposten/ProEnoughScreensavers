// ------------------------------------------------------------------ stage: shared world shading. Alpha carries distance from the eye.
struct StageU { float4x4 lvp[2]; float4 sun, sunCol, skyT, skyH, gnd, fog, fogCol, misc, dof; float4 L[32]; };
struct Vtx { float4 p, n, c; }; struct Inst { float4x4 m; float4 a; };
struct SV { float4 pos [[position]]; float3 w, n, o; float4 c, a; float ex; float mat [[flat]]; };
typedef depth2d_array<float> ShTex;
constexpr sampler s_cmp(filter::linear, address::clamp_to_edge, compare_func::less_equal);

#ifdef KIT
struct Rig { float4 A[4], B[4], C[4]; float4 g, b, h; };   // A: hip z y, knee z y. B: ankle z y, side x, bend. C: footfall at walk, trot, gallop, lift. g: leg length, legs, biped, centre z. b: half length, pitch, flex, sway. h: neck z, tail z, head share, centre y
static void kitDeform(thread float3& w, thread float3& n, Vtx v, float4 a, float4x4 M, constant Frame& F, constant Rig& R);   // kit.metal
#define KRIG , constant Rig& R [[buffer(5)]]
#else
#define KRIG
#endif
// each saver defines these three
static void deform(thread float3& w, thread float3& n, Vtx v, float4 a, constant Frame& F);
static float3 material(SV in, float3 n, float3 v, float dist, constant Frame& F, constant StageU& S, ShTex sh, texture2d<float> mir);   // v points from surface to eye
static float3 skyc(float3 d, constant Frame& F, constant StageU& S);

static float ign(float2 p, float t) { return fract(52.9829189 * fract(dot(p + 5.588 * fract(t * 7.31) * 64, float2(.06711056, .00583715)))); }
static float shade1(float3 w, constant StageU& S, ShTex sh) {     // one tap, for fog
  for (int i = 0; i < 2; i++) { float3 q = (S.lvp[i] * float4(w, 1)).xyz; if (max(abs(q.x), abs(q.y)) < .98) return sh.sample_compare(s_cmp, float2(q.x, -q.y) * .5 + .5, i, q.z); } return 1;
}
static float shadow(float3 w, float3 n, float2 px, constant StageU& S, ShTex sh) {
  float nl = dot(n, S.sun.xyz); if (nl < -.02) return 0;
  for (int i = 0; i < 2; i++) {
    float tx = 2 / (length(float3(S.lvp[i][0].x, S.lvp[i][1].x, S.lvp[i][2].x)) * sh.get_width());
    float3 q = (S.lvp[i] * float4(w + n * tx * (1.2 + 2.0 * (1 - sat(nl))), 1)).xyz; float e = max(abs(q.x), abs(q.y)); if (e > .97 && i == 0) continue; if (e > 1) return 1;
    float2 u = float2(q.x, -q.y) * .5 + .5; float s = 0, r = (i ? 1.3 : 2.4) / sh.get_width(), a = ign(px, 0) * TAU; float2x2 R = rot(a);
    for (int k = 0; k < 8; k++) { float f = (k + .5) / 8; float2 o = R * (float2(cos(k * 2.4), sin(k * 2.4)) * sqrt(f)) * r; s += sh.sample_compare(s_cmp, u + o, i, q.z); } return s / 8;
  } return 1;
}
static float3 amb(float3 n, constant StageU& S) { return mix(mix(S.skyH.rgb, S.gnd.rgb, sat(-n.y)), S.skyT.rgb, sat(n.y)); }
static float3 lamps(float3 w, float3 n, float3 v, float rough, float spec, float3 alb, constant StageU& S) {
  float3 c = 0; for (int i = 0; i < int(S.misc.x); i++) { float3 l = S.L[i * 2].xyz - w; float d2 = dot(l, l), r = S.L[i * 2].w; if (d2 > r * r) continue; l /= sqrt(d2); float at = pow(1 - d2 / (r * r), 2.0) / (1 + d2 / (r * r * .03)); float nl = sat(dot(n, l) * .8 + .2); c += S.L[i * 2 + 1].rgb * at * (alb * nl + spec * pow(sat(dot(n, normalize(l + v))), mix(220.0, 6.0, rough)) * (1.5 - rough)); } return c;
}
// the common surface: sun with soft shadows, sky light, lamps, a glossy term
static float3 lit(float3 w, float3 n, float3 v, float3 alb, float rough, float spec, float ao, float2 px, constant StageU& S, ShTex sh) {
  float nl = sat(dot(n, S.sun.xyz)); float s = nl > 0 && S.sunCol.r + S.sunCol.b > .001 ? shadow(w, n, px, S, sh) : 0; float3 h = normalize(S.sun.xyz + v); float fr = pow(1 - sat(dot(n, v)), 5.0);
  float p = mix(500.0, 5.0, sqrt(rough)); float3 c = alb * (S.sunCol.rgb * nl * s + amb(n, S) * ao);
  c += S.sunCol.rgb * s * nl * spec * pow(sat(dot(n, h)), p) * (p + 8) / 25; c += (spec + (1 - rough) * .6 * fr) * amb(reflect(-v, n), S) * ao * (1 - rough * .8);
  return c + lamps(w, n, v, rough, spec, alb, S);
}
static float3 bump(float3 n, float3 g) { return normalize(n - (g - n * dot(g, n))); }                              // g: gradient of a height function
template <typename Fn> static float3 grad3(float3 p, float e, Fn f) { float c = f(p); return float3(f(p + float3(e, 0, 0)) - c, f(p + float3(0, e, 0)) - c, f(p + float3(0, 0, e)) - c) / e; }

// open water: rippled reflection stretched towards the eye, lamp glints, body colour below
static float3 lake(float3 w, float3 v, float D, float2 px, float chop, float3 body, constant Frame& F, constant StageU& S, texture2d<float> mir) {
  float2 g = 0; float t = F.t; for (int i = 0; i < 4; i++) { float s = .22 * pow(2.3, i), e = .12; float2 p = rot(i * 1.9) * w.xz * s + t * float2(.35, .22) * (1 + i * .6); float n0 = vnoise(float3(p, t * .3)); g += rot(-i * 1.9) * float2(vnoise(float3(p + float2(e, 0), t * .3)) - n0, vnoise(float3(p + float2(0, e), t * .3)) - n0) / e * exp(-D * s * .012) * .5; }
  g *= chop; float3 n = normalize(float3(-g.x, 1, -g.y)); float2 uv = px / F.res, off = float2(dot(g, normalize(F.right.xz)), dot(g, normalize(F.fwd.xz + 1e-5)) * .7) * .11; float3 rf = 0; float j = ign(px, t), st = chop * (.018 + .05 * exp(-D * .01));
  for (int i = 0; i < 8; i++) { float k = (i + j) / 8 - .5; rf += min(mir.sample(s_lin, clamp(uv + off + float2(.1 * sin(k * 40 + j * 6) * st, k * st * 2), .002, .998)).rgb, 30.0) / 8; }
  float fr = .05 + .95 * pow(1 - sat(dot(n, v)), 4.0); float3 c = body * (S.skyT.rgb + S.skyH.rgb + S.sunCol.rgb * .15) * (1 - fr) + rf * min(fr, .93);
  c += S.sunCol.rgb * pow(sat(dot(n, normalize(v + S.sun.xyz))), 420.0) * 9 * fr; for (int i = 0; i < int(S.misc.x); i++) { float3 l = S.L[i * 2].xyz - w; float dd = length(l), R = S.L[i * 2].w * 1.6; if (dd > R) continue; c += S.L[i * 2 + 1].rgb * pow(sat(dot(n, normalize(l / dd + v))), 240.0) * .16 * pow(1 - dd / R, 2.0); } return c;
}
vertex SV stage_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], const device Vtx* V [[buffer(2)]], const device Inst* I [[buffer(3)]] KRIG) {
  Vtx a = V[v]; Inst q = I[i]; float3 w = (q.m * float4(a.p.xyz, 1)).xyz; float3x3 M = float3x3(q.m[0].xyz / max(length_squared(q.m[0].xyz), 1e-12), q.m[1].xyz / max(length_squared(q.m[1].xyz), 1e-12), q.m[2].xyz / max(length_squared(q.m[2].xyz), 1e-12)); float3 n = M * a.n.xyz;
#ifdef KIT
  if (a.p.w >= 99.5) kitDeform(w, n, a, q.a, q.m, F, R);
#endif
  deform(w, n, a, q.a, F); SV o; o.pos = F.vp * float4(w, 1); o.w = w; o.n = n; o.o = a.p.xyz; o.c = a.c; o.a = q.a; o.ex = a.n.w; o.mat = a.p.w; return o;
}
vertex float4 stage_shadow_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant StageU& S [[buffer(1)]], const device Vtx* V [[buffer(2)]], const device Inst* I [[buffer(3)]], constant int& c [[buffer(4)]] KRIG) {
  Vtx a = V[v]; Inst q = I[i]; float3 w = (q.m * float4(a.p.xyz, 1)).xyz, n = a.n.xyz;
#ifdef KIT
  if (a.p.w >= 99.5) kitDeform(w, n, a, q.a, q.m, F, R);
#endif
  deform(w, n, a, q.a, F); return S.lvp[c] * float4(w, 1);
}
fragment float4 stage_fs(SV in [[stage_in]], constant Frame& F [[buffer(0)]], constant StageU& S [[buffer(1)]], ShTex sh [[texture(0)]], texture2d<float> mir [[texture(1)]]) {
  if (S.misc.w > .5 && in.w.y < S.misc.y - .02) discard_fragment();
  float3 v = F.eye.xyz - in.w; float d = length(v); v /= d;
  if (d < .75 && smoothstep(.22, .75, d) < fract(52.9829189 * fract(dot(floor(in.pos.xy), float2(.06711056, .00583715))))) discard_fragment(); // things that brush past the lens dissolve instead of filling the screen
  float3 n = normalize(in.n); float3 c = material(in, n, v, d, F, S, sh, mir);
  if (S.misc.w > .5) { float T = exp(-d * S.fog.x * .5); c = mix(S.fogCol.rgb, c, T); }
  return float4(min(c, 100.0), min(d, 50000.0));
}
fragment float4 stage_sky(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], constant StageU& S [[buffer(1)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2); return float4(min(skyc(normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y), F, S), 100.0), 60000);
}
static float3 rayAt(float2 uv, constant Frame& F) { float2 s = float2(uv.x * 2 - 1, 1 - uv.y * 2); return F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y; }
// half resolution: light shafts (rgb) and ambient occlusion (a)
fragment float4 stage_half(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], constant StageU& S [[buffer(1)]], ShTex sh [[texture(0)]], texture2d<float> tx [[texture(1)]]) {
  float3 r = rayAt(in.uv, F), d = normalize(r); float D = tx.sample(s_lin, in.uv).a, far = min(D, S.fogCol.w), j = ign(in.pos.xy, F.t); float3 acc = 0;
  if (S.fog.w > 0) {
    const int N = 28; float mu = dot(d, S.sun.xyz), g = .72, ph = (1 - g * g) / pow(1 + g * g - 2 * g * mu, 1.5) * .22 + .12, T = 1, prev = 0;
    for (int i = 0; i < N; i++) { float z = (i + j) / N; z *= z; z *= far; float ds = z - prev; prev = z; float3 p = F.eye.xyz + d * z; float den = S.fog.x * exp(-max(p.y - S.fog.z, 0.0) * S.fog.y); float k = 1 - exp(-den * ds * 3); acc += T * k * shade1(p, S, sh); T *= 1 - k; }
    acc *= S.sunCol.rgb * ph * S.fog.w;
  }
  float ao = 1;
  if (S.misc.z > 0 && D < 2000) {
    float3 p = F.eye.xyz + d * D; float2 px = 1 / float2(tx.get_width(), tx.get_height()); float dx = tx.sample(s_lin, in.uv + float2(px.x * 2, 0)).a, dxm = tx.sample(s_lin, in.uv - float2(px.x * 2, 0)).a, dy = tx.sample(s_lin, in.uv + float2(0, px.y * 2)).a, dym = tx.sample(s_lin, in.uv - float2(0, px.y * 2)).a;
    float3 a = abs(dx - D) < abs(dxm - D) ? F.eye.xyz + normalize(rayAt(in.uv + float2(px.x * 2, 0), F)) * dx - p : p - F.eye.xyz - normalize(rayAt(in.uv - float2(px.x * 2, 0), F)) * dxm, b = abs(dy - D) < abs(dym - D) ? F.eye.xyz + normalize(rayAt(in.uv + float2(0, px.y * 2), F)) * dy - p : p - F.eye.xyz - normalize(rayAt(in.uv - float2(0, px.y * 2), F)) * dym;
    float3 n = normalize(cross(b, a)); float R = S.misc.z * (.35 + D * .035), k = R / (D * length(F.up.xyz) * 2), o = 0; float2 asp = float2(1 / F.aspect, 1);
    for (int i = 0; i < 10; i++) { float q = (i + .5) / 10, an = (i * 2.4 + j * TAU); float2 u = in.uv + float2(cos(an), sin(an)) * sqrt(q) * min(k, .12) * asp; float z = tx.sample(s_lin, u).a; float3 e = F.eye.xyz + normalize(rayAt(u, F)) * z - p; float l = length(e); o += sat(dot(e, n) / max(l, 1e-4) - .12) * smoothstep(R * 2.2, R * .4, l); }
    ao = sat(1 - o / 10 * 1.9);
  }
  return float4(acc, ao);
}
static float3 fogged(float3 c, float D, float3 d, float4 h, constant Frame& F, constant StageU& S) {
  if (D < 5e4) { float hy = S.fog.y, y0 = F.eye.y - S.fog.z, k = max(hy * d.y * D, -20.0); float od = S.fog.x * D * exp(-max(hy * y0, -3.0)) * (abs(k) > 1e-3 ? (1 - exp(-k)) / k : 1.0); float T = exp(-min(od, 40.0)); float3 fc = S.fogCol.rgb + S.sunCol.rgb * .10 * pow(sat(dot(d, S.sun.xyz)), 8.0) * S.fog.w; c = c * h.a * T + fc * (1 - T); }
  return c + h.rgb;
}
fragment float4 stage_comp(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], constant StageU& S [[buffer(1)]], texture2d<float> tx [[texture(0)]], texture2d<float> lo [[texture(1)]]) {
  float4 c = tx.read(uint2(in.pos.xy)); float D = c.a; float2 lp = 1 / float2(lo.get_width(), lo.get_height()); float4 h = 0; float w = 0;
  for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float2 u = in.uv + (float2(x, y) * 1.4) * lp; float z = tx.sample(s_lin, u).a; float k = exp(-abs(z - D) / (.02 * D + .05)) + 1e-3; h += lo.sample(s_lin, u) * k; w += k; } h /= w;
  float3 col = c.rgb;
  if (S.dof.y > 0) {                                              // thin-lens blur gathered over a golden spiral
    float2 px = 1 / F.res; float N = D; for (int i = 0; i < 4; i++) N = min(N, tx.sample(s_lin, in.uv + px * float2(i < 2 ? -.75 : .75, i % 2 ? -.75 : .75)).a); { float4 g = tx.gather(s_lin, in.uv, int2(0), component::w); N = min(N, min(min(g.x, g.y), min(g.z, g.w))); }   // edges blended with the distance count as the near surface
    float coc = clamp(abs(N - S.dof.x) / max(N, .01) * S.dof.y, 0.0, 1.0), mx = .016; float3 s = col; float tw = 1; float a0 = ign(in.pos.xy, F.t) * TAU;
    for (int i = 1; i < 36; i++) { float r = sqrt(i / 36.0); float2 u = in.uv + float2(cos(i * 2.39996 + a0) / F.aspect, sin(i * 2.39996 + a0)) * r * mx * max(coc, .35 * S.dof.y); float4 q = tx.sample(s_lin, u), g = tx.gather(s_lin, u, int2(0), component::w); q.a = min(min(g.x, g.y), min(g.z, g.w)); float cq = clamp(abs(q.a - S.dof.x) / max(q.a, .01) * S.dof.y, 0.0, 1.0); float k = q.a > N ? coc : cq; float ww = smoothstep(r * max(coc, .35 * S.dof.y) - .08, r * max(coc, .35 * S.dof.y) + .02, k) * (k > .01 ? 1 : 0); s += min(q.rgb, 12.0) * ww; tw += ww; }
    col = s / tw;
  }
  return float4(fogged(col, D, normalize(rayAt(in.uv, F)), h, F, S), 1);
}
// ------------------------------------------------------------------ additive sprites for sparks, snow, glows
struct PV { float4 pos [[position]]; float2 q; float3 col; };
static float2 corn(uint v) { const float2 c[6] = { float2(-1, -1), float2(1, -1), float2(1, 1), float2(-1, -1), float2(1, 1), float2(-1, 1) }; return c[v % 6]; }
static PV sprite(float3 p, float r, float3 col, uint v, constant Frame& F, float minPx) {
  PV o; o.q = corn(v); float4 c = F.vp * float4(p, 1); float s = max(r / length(F.up.xyz), minPx / F.res.y * c.w), sc = r / length(F.up.xyz) / s; o.pos = c.w < .06 ? float4(0, 0, -2, 1) : c + float4(o.q * s * float2(1 / F.aspect, 1), 0, 0); o.col = col * sc * sc; return o;
}
static PV streak(float3 a, float3 b, float r, float3 col, uint v, constant Frame& F, float minPx) {      // a glowing capsule from a to b
  PV o; float2 q = corn(v); o.q = q; float4 A = F.vp * float4(a, 1), B = F.vp * float4(b, 1); if (A.w < .06 || B.w < .06) { o.pos = float4(0, 0, -2, 1); o.col = 0; return o; } float2 t = normalize((B.xy / B.w - A.xy / A.w) * float2(F.aspect, 1) + 1e-6); float4 P = q.y < 0 ? A : B; float k = 1 / length(F.up.xyz), s = max(r * k, minPx / F.res.y * P.w); P.xy += (float2(-t.y, t.x) * q.x + t * q.y) * s * float2(1 / F.aspect, 1); o.pos = P; o.col = col * min(1.0, r * k / s); return o;
}
fragment float4 glow_fs(PV in [[stage_in]]) { float d = dot(in.q, in.q); return float4(in.col * exp(-d * 4.5) * sat(1.2 - d), 0); }
fragment float4 bolt_fs(PV in [[stage_in]]) { float x = in.q.x, y = sat(1 - in.q.y * in.q.y); float k = exp(-x * x * 22) * 1.0; return float4((in.col * exp(-x * x * 5) + float3(1) * dot(in.col, float3(.3)) * k) * y, 0); }

struct Spr { float4 a, b, c; };
struct GV { float4 pos [[position]]; float2 q; float3 col; float4 b; };
vertex GV spr_glow_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], const device Spr* S [[buffer(2)]]) { Spr s = S[i]; PV p = sprite(s.a.xyz, s.a.w, s.c.rgb, v, F, 1.6); GV o; o.pos = p.pos; o.q = p.q; o.col = p.col; o.b = s.b; return o; }
vertex PV spr_bolt_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], const device Spr* S [[buffer(2)]]) { Spr s = S[i]; return streak(s.a.xyz, s.b.xyz, s.a.w, s.c.rgb, v, F, 1.3); }
fragment float4 spr_glow_fs(GV in [[stage_in]]) {
  float d = length(in.q); if (in.b.x < .5) return float4(in.col * exp(-d * d * 5) * sat(1.1 - d), 0);                       // 0: soft light
  float a = in.b.y; float3 p = float3(in.q * 2.2, in.b.z * 17 + a * 1.4);                                                    // 1: rolling fireball, age 0..1
  float n = fbm(p * 1.6 + fbm(p * 2.2, 3) * 1.3, 5), r = d * (1.05 + .3 * a) + (n - .5) * 1.0; float k = smoothstep(.92, .30, r) * (1 - a); float h = sat(k * 1.5 - a * .7 + (n - .45) * 1.1);
  return float4(in.col * blackbody(h * 1.05) * k * (.4 + 7 * h * h) * (1 - a * a), 0);
}
