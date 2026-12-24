static void deform(thread float3& w, thread float3& n, Vtx v, float4 a, constant Frame& F) { if (v.p.w == 3) { float k = v.n.w; w += float3(sin(F.t * 1.3 + a.x * 20 + k * 2), .6 * sin(F.t * 2.1 + a.x * 40), cos(F.t * 1.1 + a.x * 20)) * .20 * k * k; } }
static float3 sandc(float3 w) { float r = vnoise(float3(w.x * .9 + w.z * .4, 0, w.z * .9) + vnoise(w * .4) * 2); return float3(.80, .66, .47) * (.86 + .10 * r + .10 * vnoise(w * 7)); }
static float3 material(SV in, float3 n, float3 v, float dist, constant Frame& F, constant StageU& S, ShTex sh, texture2d<float> mir) {
  int m = int(in.mat + .1); float3 w = in.w, a = in.c.rgb; float dusk = F.p1.x;
  if (m == 1) {
    float sl = 1 - n.y, h = w.y, nz = fbm(w * .11, 4); float3 sand = sandc(w); sand *= mix(.50, 1.0, smoothstep(.05, .55, h + .12 * sin(F.t * .7 + w.x * .07 + w.z * .05)));
    float3 gr = mix(float3(.085, .135, .032), float3(.19, .21, .062), fbm(w * .3, 4)); float3 rk = mix(float3(.17, .14, .115), float3(.30, .26, .21), fbm(w * float3(.25, .9, .25), 4)); a = mix(sand, gr, smoothstep(2.6, 4.2, h + 2.4 * (nz - .5))); a = mix(a, rk, smoothstep(.34, .52, sl + .25 * (nz - .5)) * smoothstep(4.0, 8.0, h));
    float3 g = float3(vnoise(w * 1.3 + float3(.2, 0, 0)) - vnoise(w * 1.3), 0, vnoise(w * 1.3 + float3(0, 0, .2)) - vnoise(w * 1.3)) * 1.0; n = bump(n, g * sat(1.2 - dist / 300)); return lit(w, n, v, a, .9, .02, 1, in.pos.xy, S, sh);
  }
  if (m == 3 || m == 4) {
    if (m == 3 && dot(n, v) < 0) n = -n; a *= .75 + .5 * in.a.x; if (m == 4) { float q = vnoise(w * 3.2) * .6 + vnoise(w * 7.5) * .4; a *= .35 + 1.25 * q; a = mix(a, float3(.17, .20, .05), .4 * step(.72, in.a.x)); n = normalize(n + (float3(vnoise(w * 4), vnoise(w * 4 + 9), vnoise(w * 4 + 19)) - .5) * 1.1); }
    float s = shadow(w, S.sun.xyz, in.pos.xy, S, sh); float3 c = a * (S.sunCol.rgb * sat(dot(n, S.sun.xyz) * .85 + .15) * s + amb(n, S)); c += a * float3(1.3, 1.15, .4) * S.sunCol.rgb * s * (m == 3 ? sat(-dot(n, S.sun.xyz)) * .5 + pow(sat(dot(-v, S.sun.xyz)), 6.0) * .8 : .06); c += S.sunCol.rgb * s * (m == 3 ? .10 : .02) * pow(sat(dot(n, normalize(v + S.sun.xyz))), 20.0); return c + lamps(w, n, v, .6, .03, a, S);
  }
  if (m == 6) return a * mix(.22, 1.0, dusk) * (.8 + .2 * vnoise(float3(w * .7))) * (a.r > 5 ? .8 + .3 * sin(F.t * 13 + w.x) : 1.0);
  if (m == 8) { float2 q = w.xz * 2.2; float c = 0; for (int i = 0; i < 3; i++) { q += float2(sin(q.y * 1.7 + F.t * 1.1), cos(q.x * 1.5 - F.t * .9)) * .6; c += pow(1 - abs(sin(q.x + i)), 6.0); } n = normalize(float3(.03 * sin(q.x * 2), 1, .03 * cos(q.y * 2))); float fr = .03 + .97 * pow(1 - sat(dot(n, v)), 5.0); float3 k = a * (S.sunCol.rgb * .25 + amb(float3(0, 1, 0), S) * .6) * (.8 + .35 * c) + float3(.05, .55, .75) * dusk * (.9 + .4 * c); return mix(k, skyc(reflect(-v, n), F, S), fr); }
  if (m == 7) { float st = vnoise(float3((abs(in.n.x) > abs(in.n.z) ? w.z : w.x) * 9 + w.x + w.z, w.y * 1.2, 1)); a *= .55 + .75 * st; return lit(w, n, v, a, .95, .01, 1, in.pos.xy, S, sh); }
  if (m == 5 || m == 2) a *= .72 + .5 * vnoise(float3(w.x * 3.3, w.y * (m == 2 ? 6.0 : 1.5), w.z * 3.3));
  if (m == 9 && in.c.w > .5) { if (dot(n, v) < 0) n = -n; return lit(w, n, v, a, .8, .02, 1, in.pos.xy, S, sh) + a * S.sunCol.rgb * .28 * sat(-dot(n, S.sun.xyz) + .2); }
  return lit(w, n, v, a, m == 9 ? .35 : .7, m == 9 ? .06 : .03, 1, in.pos.xy, S, sh);
}
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float night = F.p0.x, gold = F.p0.y, y = max(d.y, 0.0), sd = sat(dot(d, S.sun.xyz)); float3 c = mix(S.skyH.rgb, S.skyT.rgb, 1 - exp(-y * mix(4.2, 2.8, gold)));
  c += float3(1.0, .30, .16) * gold * exp(-y * 5) * pow(sat(dot(normalize(d.xz + 1e-5), normalize(S.sun.xz)) * .5 + .5), 3.0) * .75;
  if (d.y > -.02) {
    float2 p = d.xz / (y + .10); float n = fbm(float3(p * .55 + F.t * .004, F.t * .006), 6), n1 = fbm(float3(p * .55 + S.sun.xz * .10 + F.t * .004, F.t * .006), 6); float cu = smoothstep(.50, .74, n) * smoothstep(.0, .14, d.y), li = sat(.55 + (n - n1) * 5);
    float3 cc = mix(S.skyH.rgb * .62, S.sunCol.rgb * mix(.26, .30, gold) + S.skyH.rgb * .45, li); cc = mix(cc, float3(1.6, .50, .20) * (.35 + li), gold * .6); cc = mix(cc, float3(.05, .07, .13) * (.5 + li), night); c = mix(c, cc, cu * .85);
    float ci = smoothstep(.48, .85, fbm(float3(p.x * .35 + p.y * .12, p.y * 1.5, 8) + n * .8, 5)) * smoothstep(.04, .3, d.y) * (1 - cu); c = mix(c, S.skyH.rgb * .9 + S.sunCol.rgb * .12, ci * .45 * (1 - night * .8));
    if (night > .01) { float3 q = d * 190, i = floor(q); float h = h31(i); c += night * (1 - cu) * step(.988, h) * smoothstep(.32, .0, length(fract(q) - .5)) * (.4 + 3 * fract(h * 791.0)) * float3(.9, 1, 1.3) * smoothstep(.02, .25, d.y); float mw = exp(-pow(dot(d, normalize(float3(.62, .35, -.70))) * 4.5, 2.0)); c += night * mw * float3(.10, .11, .17) * pow(fbm(d * 7, 6), 2.0) * 2.6 * (1 - cu); }
  }
  float disk = smoothstep(.99985, .99993, sd); if (night > .5) { c += float3(1.5, 1.55, 1.6) * smoothstep(.99972, .99980, sd) * (.65 + .5 * fbm(d * 60, 3)) + float3(.10, .15, .26) * (pow(sd, 400.0) * 2 + pow(sd, 20.0) * .35); }
  else c += S.sunCol.rgb * (disk * 22 * (1 - F.p0.w) + smoothstep(.9988, .9996, sd) * 6 * gold + pow(sd, 260.0) * .55 + pow(sd, 18.0) * mix(.05, .10, gold)); return c;
}
// ------------------------------------------------------------------ the sea
struct WV { float4 pos [[position]]; float3 w; float d; };
static float bed(float2 p, texture2d<float> h, float E) { return h.sample(s_lin, p / E + .5).r - 60 * smoothstep(.42, .5, length(p) / E); }
static float3 waves(float2 p, float t, float calm, thread float2& g) {      // height sum and slope of travelling waves
  float y = 0; g = 0; float A = mix(.42, .035, calm), L = 34; float a = .4; for (int i = 0; i < 7; i++) { float2 d = float2(cos(a), sin(a)); float k = TAU / L, w = sqrt(9.8 * k), ph = dot(p, d) * k - w * t; float s = sin(ph), e = exp(s - 1); y += A * (e - .4); g += d * k * A * e * cos(ph); A *= .62; L *= .57; a += 2.1; } return float3(0, y, 0);
}
vertex WV sea_vs(uint v [[vertex_id]], constant Frame& F [[buffer(0)]], texture2d<float> H [[texture(2)]]) {
  const int NA = 260, NR = 220; uint q = v / 6; float2 c = corn(v) * .5 + .5; float i = q % NA + c.x, j = q / NA + c.y; float a = i / NA * TAU, r = .4 * pow(20000.0, j / NR); float2 p = F.eye.xz + float2(cos(a), -sin(a)) * r; float b = bed(p, H, F.p0.z), calm = smoothstep(-14.0, -4.0, b); float2 g; float y = waves(p, F.t, calm, g).y * smoothstep(1200.0, 200.0, r); WV o; o.w = float3(p.x, y, p.y); o.pos = F.vp * float4(o.w, 1); o.d = r; return o;
}
static float caust(float2 p, float t) { float c = 1; float2 q = p; for (int i = 0; i < 4; i++) { float k = t * (1 - .28 * i); q = p + float2(cos(k - q.x) + sin(k + q.y), sin(k - q.y) + cos(k + q.x)); c += 1 / length(float2(p.x / (sin(q.x + k) * 200), p.y / (cos(q.y + k) * 200))); } return min(pow(abs(1.17 - pow(c / 4, 1.4)), 8.0), 1.0); }
fragment float4 sea_fs(WV in [[stage_in]], constant Frame& F [[buffer(0)]], constant StageU& S [[buffer(1)]], ShTex sh [[texture(0)]], texture2d<float> mir [[texture(1)]], texture2d<float> H [[texture(2)]]) {
  float3 w = in.w, v = F.eye.xyz - w; float D = length(v); v /= D; float E = F.p0.z, t = F.t, b = bed(w.xz, H, E), dep = max(w.y - b, 0.0), calm = smoothstep(-14.0, -4.0, b); if (dep < .004 && b > .05) discard_fragment();
  float2 g; waves(w.xz, t, calm, g); float fd = exp(-D / 260); for (int i = 0; i < 3; i++) { float s = 1.1 * pow(2.1, i), e = .15; float2 p = rot(i * 1.9) * w.xz * s + t * float2(.7, .4) * (1 + i * .5); float n0 = vnoise(float3(p, t * .5)); g += (rot(-i * 1.9) * float2(vnoise(float3(p + float2(e, 0), t * .5)) - n0, vnoise(float3(p + float2(0, e), t * .5)) - n0)) / e * mix(.12, .055, calm) / (1 + i * .5) * fd; }
  float3 n = normalize(float3(-g.x, 1, -g.y)); if (dot(n, v) < .02) n = normalize(n + v * .1);
  // look through to the bottom
  float3 rf = refract(-v, n, .75); float2 bp = w.xz + rf.xz / max(-rf.y, .25) * min(dep, 6.0); float b2 = bed(bp, H, E), d2 = max(w.y - b2, .02), path = d2 / max(-rf.y, .3) + d2; float night = F.p0.x, gold = F.p0.y;
  float coral = smoothstep(.50, .66, fbm(float3(bp * .085, 3), 4)) * smoothstep(-.8, -1.8, b2); float3 bc = sandc(float3(bp.x, 0, bp.y)) * .92; bc = mix(bc, float3(.10, .115, .075) * (.6 + vnoise(float3(bp * 1.2, 1))), coral * .85); float cs = caust(fmod(bp * .85, TAU * 40.0) - 90, t * .8) * smoothstep(9.0, .5, d2) * exp(-D * .012);
  float3 sl = S.sunCol.rgb * sat(S.sun.y * 1.1) + S.skyT.rgb * .7 + S.skyH.rgb * .3; float shd = D < 260 ? .35 + .65 * shadow(float3(bp.x, w.y, bp.y), float3(0, 1, 0), in.pos.xy, S, sh) : 1; float3 ab = float3(.42, .070, .042); float3 deep = float3(.004, .060, .105) * sl * .5; float3 under = bc * sl * .42 * shd * (.85 + .9 * cs) * exp(-ab * path) + deep * (1 - exp(-path * .12)) + float3(.0, .30, .33) * sl * .10 * (1 - exp(-path * .30)) * exp(-d2 * .10);
  under += float3(.05, .55, .75) * F.p1.x * .0;
  float2 uv = in.pos.xy / F.res; float2 off = n.xz * float2(.9, .55) * min(1.0, 14 / D + .10); float3 rs = reflect(-v, n); rs.y = abs(rs.y); float4 mr = mir.sample(s_lin, clamp(uv + off * float2(1, 1) * .35, .002, .998)); float3 refl = mr.a < 5e4 && mr.a > 0 ? mr.rgb : (D < 900 ? mr.rgb : skyc(rs, F, S)); float fr = .02 + .98 * pow(1 - sat(dot(n, v)), 5.0); fr = min(fr, .92);
  float3 c = mix(under, refl, fr); float3 h = normalize(v + S.sun.xyz); float shs = D < 260 ? shadow(w, float3(0, 1, 0), in.pos.xy, S, sh) : 1; float ro = mix(900.0, 160.0, sat(D / 500)); c += S.sunCol.rgb * shs * pow(sat(dot(n, h)), ro) * (ro + 8) / 25 * .55 * fr * 4;
  for (int i = 0; i < int(S.misc.x); i++) { float3 l = S.L[i * 2].xyz - w; float dd = length(l), R = S.L[i * 2].w * 2.2; if (dd > R) continue; l /= dd; c += S.L[i * 2 + 1].rgb * pow(sat(dot(n, normalize(l + v))), 260.0) * 1.1 * pow(1 - dd / R, 2.0) * (S.L[i * 2].w > 100 ? .10 : .25); }
  // foam: the shoreline swash and the breaking reef
  float sw = .5 + .5 * sin(t * .7 + w.x * .07 + w.z * .05), fn = fbm(float3(w.xz * .9, t * .25), 4), f2 = fbm(float3(w.xz * 3.2, t * .5), 3); float fo = smoothstep(.30 + .20 * sw, .0, dep) * smoothstep(.30, .6, fn + .2); fo += smoothstep(.10, .0, abs(dep - .42 - .30 * sw)) * smoothstep(.42, .62, fn) * .7 * smoothstep(0.0, .2, -b);
  float rr = length(w.xz); float rf2 = smoothstep(270.0, 300.0, rr) * smoothstep(3.4, 1.0, dep); fo += rf2 * smoothstep(.40, .62, fn * .7 + .4 * pow(.5 + .5 * sin(rr * .35 + t * 1.2 + fn * 6), 3.0)) ; fo += smoothstep(.62, .85, fbm(float3(w.xz * .16, t * .1), 4) + w.y * .5) * (1 - calm) * .6; fo = sat(fo) * (.45 + .75 * f2);
  c = mix(c, float3(.92) * (S.sunCol.rgb * (.25 + .45 * sat(S.sun.y)) * shs + amb(float3(0, 1, 0), S)), sat(fo)); (void)night; (void)gold; return float4(min(c, 80.0), min(D, 50000.0));
}
