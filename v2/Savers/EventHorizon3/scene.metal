#define NS 20
static float pn(float3 p, float per) {     // periodic value noise
  float3 i = floor(p), f = p - i; f = f * f * (3 - 2 * f); float r = 0;
  for (int k = 0; k < 8; k++) { float3 o = float3(k & 1, (k >> 1) & 1, k >> 2), c = i + o; c -= floor(c / per) * per; float3 w = mix(1 - f, f, o); r += w.x * w.y * w.z * h31(c + per * 7.0); }
  return r;
}
kernel void bake_noise(texture3d<float, access::write> o [[texture(0)]], uint3 i [[thread_position_in_grid]]) {
  if (any(i >= uint3(96))) return; float3 p = (float3(i) + .5) / 96;
  float a = 0, b = 0, w = .5; for (float f = 4; f < 65; f *= 2) { a += w * pn(p * f, f); b += w * abs(pn(p.zxy * f, f) * 2 - 1); w *= .5; }
  o.write(float4(a, 1 - b * 1.6, 0, 0), i);
}
constexpr sampler s_ty(filter::linear, s_address::repeat, t_address::clamp_to_edge);
kernel void bake_sky(texture2d<float, access::write> o [[texture(0)]], uint2 i [[thread_position_in_grid]]) {
  uint2 R = uint2(o.get_width(), o.get_height()); if (any(i >= R)) return;
  float2 a = (float2(i) + .5) / float2(R) * float2(TAU, PI); float3 d = float3(sin(a.y) * cos(a.x), cos(a.y), sin(a.y) * sin(a.x));
  float3 g = normalize(float3(.35, .82, .3)); float lat = dot(d, g);
  float3 q = d * 2.3; float3 w = float3(fbm(q + 3, 5), fbm(q + 17, 5), fbm(q + 31, 5));
  float n1 = fbm(q * 1.4 + w * 2.2, 8), n2 = fbm(q * 2.6 + w * 2.6 + 9, 8), dustn = fbm(q * 3.4 + w * 1.7 + 40, 9);
  float band = exp(-lat * lat * 9), core = exp(-lat * lat * 38);
  float dust = smoothstep(.40, .66, dustn) * core;
  float3 c = float3(.0010, .0016, .0036);
  c += band * pow(n1, 2.2) * float3(.10, .15, .36) + core * pow(n2, 2.0) * float3(.50, .32, .20);
  c += pow(sat(n2 * 1.7 - .62), 3.0) * band * float3(1.0, .30, .55) * .6 + pow(sat(n1 * 1.8 - .66), 3.0) * float3(.08, .32, .60) * .9;
  float3 h = normalize(float3(-.55, -.25, .8)); float cl = smoothstep(.72, .98, dot(d, h)), f1 = fbm(q * 3.1 + w * 3.2 + 60, 9), f2 = fbm(q * 5.3 + w * 2.4 + 80, 8); c += cl * (pow(sat(f1 * 1.9 - .6), 2.0) * float3(.06, .30, .36) * 1.5 + pow(sat(f2 * 2.0 - .74), 2.0) * float3(.75, .28, .12) * 1.4);
  c *= 1 - .88 * dust; o.write(float4(c * .75, 1), i);
}
static float3 starfield(float3 d) {
  float3 c = 0;
  for (int k = 0; k < 3; k++) {
    float s = 60 + 75.0 * k; float3 g = d * s, id = floor(g), f = fract(g) - .5; float h = h31(id + 31.0 * k);
    if (h > .955) { float3 r = h33(id + 5.0), o = (r - .5) * .55; float m = pow((h - .955) / .045, 7.0) * 26 + .35; float e = dot(f - o, f - o); c += m * exp(-e * (420.0 / (1 + k * 1.1))) * mix(float3(1.25, .82, .55), float3(.6, .8, 1.4), r.z); }
  }
  return c;
}
// ------------------------------------------------------------------ Hubble's sky: galaxies of every kind, and stars with telescope spikes
static float3 galaxy(float2 p, float4 h, int hi) {                 // p: disc plane, radius 1; h: four random numbers
  float r = length(p); if (r > 1) return 0; float edge = smoothstep(1.0, .55, r), th = atan2(p.y, p.x);
  float3 warm = mix(float3(1.0, .72, .42), float3(1.0, .58, .30), h.w), blue = mix(float3(.45, .62, 1.15), float3(.62, .66, 1.0), h.z);
  if (h.x < .30) return warm * (exp(-pow(r * 9, .55) * 2.2) * 9.0) * edge;                       // elliptical
  if (h.x < .42) { float n = vnoise(float3(p * 5, h.y * 90)), m = vnoise(float3(p * 13, h.y * 50)); return (blue * n * n * 2.4 + float3(1.2, .35, .55) * pow(m, 6.0) * 3) * exp(-r * r * 5) * edge; }          // irregular
  float n = vnoise(float3(p * 9, h.y * 70)), m = hi ? vnoise(float3(p * 27, h.y * 30)) : .5, arms = h.y < .7 ? 2 : 4, wind = mix(3.0, 6.5, h.z);
  float bar = h.w > .6 ? exp(-abs(cos(h.y * 6) * p.y - sin(h.y * 6) * p.x) * 26) * smoothstep(.34, .20, r) : 0;
  float ph = arms * (th - log(r + .035) * wind / arms * 1.35) + (n - .5) * 2.4, arm = pow(.5 + .5 * cos(ph), 2.2), dust = pow(.5 + .5 * cos(ph + .95), 5.0) * smoothstep(.05, .16, r);
  float disk = exp(-r * 4.2) * edge; float3 c = mix(warm, blue, smoothstep(.05, .42, r)) * disk * (.35 + 3.0 * arm * (.4 + 1.1 * n)); c += float3(1.5, .34, .55) * pow(arm, 3.0) * smoothstep(.62, .85, hi ? m : n) * disk * 4 * step(.12, r);
  c += blue * smoothstep(.70, .92, m) * arm * disk * 4.5; c *= 1 - .72 * dust * (.4 + .6 * n); return c + warm * (exp(-r * 17) * 5.0 + bar * 1.1);
}
static float3 faceOf(float3 d, thread float2& uv) { float3 a = abs(d); if (a.x > a.y && a.x > a.z) { uv = d.yz / a.x; return float3(d.x > 0 ? 1 : 2, 0, 0); } if (a.y > a.z) { uv = d.zx / a.y; return float3(d.y > 0 ? 3 : 4, 0, 0); } uv = d.xy / a.z; return float3(d.z > 0 ? 5 : 6, 0, 0); }
static float3 galaxies(float3 d, float dens) {
  float2 uv; float f = faceOf(d, uv).x; float3 c = 0; const float N[4] = { 5, 13, 31, 70 };
  for (int k = 0; k < 4; k++) { float2 g = uv * N[k], id = floor(g), q = fract(g) - .5; float4 h = float4(h22(id + f * 37 + k * 91), h22(id + f * 53 + k * 17 + 200)); if (h.x > dens) continue; float4 e = float4(h22(id * 1.7 + f * 11 + 7 * k), h22(id * 2.3 + f * 29 + 5));
    float sz = mix(.12, .34, e.x * e.x); q -= (e.zw - .5) * (.96 - 2 * sz); q = rot(h.y * TAU) * q; q.y /= mix(.16, 1.0, h.z); float3 v = galaxy(q / sz, float4(e.y, h.w, e.z, e.x), k < 2) * mix(.32, .55, e.w); c += v * (k > 1 ? mix(float3(1), float3(1.5, .72, .42), h.w) * 1.3 : float3(1)); }
  return c;
}
static float3 spikes(float2 q, float w, float m) {                    // a bright star through a telescope: core, halo and four vanes
  float r = length(q); float2 a = abs(q); float s = exp(-a.x * 26 / m) / (1 + a.y * a.y / (w * w)) + exp(-a.y * 26 / m) / (1 + a.x * a.x / (w * w)); return float3(1.0, .96, .92) * (4.0 / (1 + r * r / (w * w * 2.2))) + float3(.8, .9, 1.1) * s * .9 + float3(.4, .55, 1.0) * .012 / (r * 14 + .05) * smoothstep(.45, .1, r);
}
static float3 bigStars(float3 d, float N, float dens, float px) {
  float2 uv; float f = faceOf(d, uv).x; float2 g = uv * N, id = floor(g), q = fract(g) - .5; float2 h = h22(id + f * 71 + 9); if (h.x > dens) return 0; float2 e = h22(id * 1.3 + f * 19); q -= (e - .5) * .3; float m = mix(.25, 1.0, pow(h.y, 3.0)) * 1.3;
  float ed = smoothstep(.34, .22, max(abs(q.x), abs(q.y))); return spikes(q, max(px * N * 1.1, .0032), m) * m * ed * mix(float3(1.2, .78, .52), float3(.62, .80, 1.35), fract(h.y * 17.3)) * .9;
}
static float3 deepSky(float3 d, constant Frame& F) { float px = 2 * length(F.up.xyz) / F.res.y; return galaxies(d, .55) * .55 + bigStars(d, 5, .42, px) * .8; }
// ------------------------------------------------------------------ an ocean world with one standing wave
static float3 worldCol(float3 n, float3 v, float3 L, float t, float3 pc) {
  float3 q = n; q.xz = rot(t * .045) * q.xz; float w = fbm(q * float3(18, 34, 18) + float3(0, t * .15, 0), 5), cl = smoothstep(.44, .70, fbm(q * float3(2.2, 4.6, 2.2) + fbm(q * 3.1 + 3, 5) * 2.6, 7));
  float ridge = pow(sat(1 - abs(q.y - .22 + .03 * sin(q.x * 3)) * 24), 3.0) * smoothstep(-.2, .5, q.x); float3 nn = normalize(n + (w - .5) * .03); float nl = dot(nn, L), day = smoothstep(-.12, .35, nl);
  float3 c = mix(float3(.010, .055, .10), float3(.05, .17, .20), w) * 2.0 * day + float3(1, .85, .7) * pow(sat(dot(reflect(v, nn), L)), 40.0) * .9 * day; c += float3(.55, .75, .85) * ridge * day * 1.2; c = mix(c, float3(1.0, .82, .66) * (day * 1.5 + .008), cl * .85);
  float rim = pow(1 - sat(dot(n, -v)), 3.2); return c + float3(.30, .62, 1.3) * rim * (day * 1.3 + .03);
}
// ------------------------------------------------------------------ inside: a real four-dimensional lattice, sliced by our three
static float3 tesseract(float2 s, constant Frame& F) {
  float t = F.t, u = F.p5.y; float3 ro = float3(.3 * sin(t * .21), .3 * cos(t * .17), t * .55), rd = normalize(float3(s * float2(F.aspect, 1) * .75, 1)); rd.xy = rot(t * .10) * rd.xy; rd.xz = rot(.45 * sin(t * .13)) * rd.xz; rd.yz = rot(.35 * sin(t * .11 + 1)) * rd.yz;
  float A = t * .16, B = .7 + .35 * sin(t * .09); float3 col = 0; float d = .05;
  for (int i = 0; i < 92; i++) {
    float3 p = ro + rd * d; float4 q = float4(p, .35 * sin(t * .12)); q.xw = rot(A) * q.xw; q.yz = rot(B * .35) * q.yz; q.zw = rot(A * .6) * q.zw; float4 id = floor(q + .5), a = abs(q - id), a2 = a * a;
    float hi = max(max(a2.x, a2.y), max(a2.z, a2.w)), sum = dot(a2, float4(1)); float lo = min(min(a2.x, a2.y), min(a2.z, a2.w)), mx2 = max(max(min(a2.x, a2.y), min(a2.z, a2.w)), min(max(a2.x, a2.y), max(a2.z, a2.w))); (void)lo;
    float line = sqrt(max(sum - hi - mx2, 0.0)), node = sqrt(max(sum - hi, 0.0)); float w = .010 + .0045 * d, st = clamp(line * .5, w * .8, .16);          // distance to the lattice's square faces, seen as threads
    float h = h21(id.xy + id.zw * 7.3), run = pow(.5 + .5 * sin(dot(q, float4(3, 2.3, 2.9, 1.7)) * 2 - t * 3 + h * 20), 10.0);
    float3 k = mix(float3(1.25, .56, .16), float3(.30, .62, 1.5), smoothstep(.35, .65, vnoise(float3(id.xyz) * .6 + id.w))); float at = exp(-d * .30) * smoothstep(.05, .7, d);
    float cr = exp(-line * line / (w * w)), hl = exp(-line * 26.0); col += k * ((.55 + 5.5 * run) * cr + (.05 + .5 * run) * hl) * st * at * 7 + k * 26 * exp(-node * node / (w * w * 3)) * st * at; d += st; if (d > 16) break;
  }
  float g = exp(-dot(s, s) * 2.5); return col * .55 + mix(float3(.9, .45, .15), float3(.3, .5, 1.2), u) * g * .10;
}
static float4 hole(float2 s, float2 px, constant Frame& F, constant float4* S, texture3d<float> N, texture2d<float> sky);
fragment float4 v2_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], constant float4* S [[buffer(1)]], texture3d<float> N [[texture(0)]], texture2d<float> sky [[texture(1)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2); float in_ = F.p5.x, wh = F.p5.z;      // in_: 1 = inside the tesseract, wh: radius of the exit wormhole
  if (in_ > .5) {
    float2 q = s * float2(F.aspect, 1); float r = length(q) / max(wh, 1e-4);
    if (wh > 0 && r < 1) { float z = sqrt(1 - r * r); float2 l = s * mix(1.0, .55 + .45 / (z + .35), smoothstep(2.6, .6, wh)); float4 c = hole(l, in.pos.xy, F, S, N, sky); return c + float4(float3(.5, .8, 1.6) * pow(r, 26.0) * 2.5, 0); }      // the way out is a sphere holding another sky
    float2 w = wh > 0 ? s * (1 - .55 / (r * r)) : s; float3 c = tesseract(w, F); c += float3(.6, .8, 1.5) * exp(-abs(r - 1) * 16) * step(1e-3, wh) * 1.2; return float4(c * (1 + 14 * F.p5.w) + F.p5.w * float3(5, 4.4, 4), 1);
  }
  float4 c = hole(s, in.pos.xy, F, S, N, sky); return float4(c.rgb * (1 + 3 * F.p5.w) + F.p5.w * F.p5.w * float3(5, 4.4, 4), 1);
}
struct TA { float k; };
fragment float4 taa_fs(FSQ in [[stage_in]], constant TA& u [[buffer(0)]], texture2d<float> a [[texture(0)]], texture2d<float> h [[texture(1)]]) {     // steady the ray jitter; clamped to the neighbourhood so nothing ghosts
  int2 p = int2(in.pos.xy), R = int2(a.get_width(), a.get_height()); float3 c = a.read(uint2(p)).rgb, lo = c, hi = c; for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float3 q = a.read(uint2(clamp(p + int2(x, y), int2(0), R - 1))).rgb; lo = min(lo, q); hi = max(hi, q); }
  return float4(mix(c, clamp(h.read(uint2(p)).rgb, lo, hi), u.k), 1);
}
static float4 hole(float2 s, float2 px, constant Frame& F, constant float4* S, texture3d<float> N, texture2d<float> sky) {
  float3 p = F.eye.xyz, v = normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y); float boost = 1;
  float be = length(F.p6.xyz); if (be > .01) {                  // moving near light speed: the sky crowds forward, brighter and bluer
    float3 b = F.p6.xyz, bn = b / be; float g = 1 / sqrt(1 - be * be), mu = dot(v, bn); boost = g * (1 + be * mu) ; float3 vp = (v + bn * ((g - 1) * mu - g * be)) / (g * (1 - be * mu)); v = normalize(vp); boost = 1 / (g * (1 - be * dot(v, bn))); }
  float re = length(p); if (re < 12) {                           // what an observer hovering here really sees: close in, the whole sky shrinks to a coin overhead
    float3 er = p / re; float k = 1 / sqrt(max(1 - 1 / re, .002)), vr = dot(v, er); v = normalize(er * vr + (v - er * vr) * mix(k, 1.0, smoothstep(7.0, 12.0, re))); boost *= clamp(k, 1.0, 1.35); }
  float3 Lw = normalize(-F.p3.xyz);
  float flare = F.p0.x, star = F.p0.y, shred = F.p0.z, t = F.t;
  float3 hv = cross(p, v); float h2 = dot(hv, hv);
  float jit = fract(52.9829189 * fract(dot(px, float2(.06711056, .00583715))) + fract(F.t * 7.13));
  float3 col = 0; float T = 1; bool fell = false;
  // bounding sphere of the debris: skip the capsule tests when far from it
  float3 bc = 0; for (int i = 0; i < NS; i += 3) bc += S[i].xyz / 7; float br = 0; for (int i = 0; i < NS; i++) br = max(br, length(S[i].xyz - bc)); br += 1.6; float yb = 0; for (int i = 0; i < NS; i++) yb = max(yb, abs(S[i].y) + 2.6 * S[i].w);
  const float RI = 2.6, RO = 12.0; int steps = int(F.p1.x); float first = 1;
  for (int i = 0; i < steps; i++) {
    float r2 = dot(p, p), r = sqrt(r2);
    if (r < 1.0) { fell = true; break; }
    if (r > 34 && dot(p, v) > 0) break;
    float rc = length(p.xz), hd = .045 * rc + .05, ay = abs(p.y);
    float ds = max(.07 * r * smoothstep(-.02, .28, abs(r - 1.5)) , .035) * (r > 8 ? 1.6 : 1.0);
    if (rc > RI - .4 && rc < RO + 1) ds = min(ds, max(.50 * hd, (ay - 2.0 * hd) * .7 + .1));
    bool nearS = star > .001 && ay < yb + .3 && length(p - bc) < br; float dS = 1e3, wS = 1, uS = 0;
    if (nearS) {
      for (int k = 0; k < NS - 1; k++) { float3 a = S[k].xyz, ab = S[k + 1].xyz - a, ap = p - a; float q = sat(dot(ap, ab) / max(dot(ab, ab), 1e-6)); float w = mix(S[k].w, S[k + 1].w, q), d = length(ap - ab * q) / w; if (d < dS) { dS = d; wS = w; uS = (k + q) / (NS - 1); } }
      ds = min(ds, max((dS - 2.4) * wS * .75, .20 * wS));
    }
    if (F.p3.w > 0) {                                           // the planet: exact hit test on the straight piece of the ray
      float3 o = p - F.p3.xyz; float b = dot(o, normalize(v)), c = dot(o, o) - F.p3.w * F.p3.w, D = b * b - c; if (D > 0 && b < 0) { float h = -b - sqrt(D); if (h < ds * 1.05 && h > -.02) { float3 hp = p + normalize(v) * h, n = normalize(hp - F.p3.xyz); col += T * worldCol(n, normalize(v), Lw, t, F.p3.xyz); T = 0; break; } }
      if (b < 0) ds = min(ds, max((length(o) - F.p3.w) * .9, .12));
    }
    if (first > 0) { ds *= jit; first = 0; }
    v += -1.5 * h2 * p / (r2 * r2 * r) * ds; p += v * ds;         // Schwarzschild light bending
    // --- disk
    rc = length(p.xz); ay = abs(p.y); hd = .045 * rc + .05;
    if (rc > RI && rc < RO && ay < 3 * hd) {
      float om = 1.45 / pow(rc, 1.5), ph = atan2(p.z, p.x); float dens = 0, fine = 0;
      const float P = 26; // two crossfaded shear phases keep the spiral winding from ever smearing out
      for (int k = 0; k < 2; k++) {
        float tt = t / P + .5 * k, fr = fract(tt), w = 1 - abs(fr * 2 - 1); float a = (ph + om * (fr - .5) * P * 1.6 + t * .10) / TAU + floor(tt) * .37;
        float2 n = N.sample(s_rep, float3(a * 2, rc * .22, p.y * .25 + .31 * k)).rg, n2 = N.sample(s_rep, float3(a * 3, rc * .95, p.y * .6 + .13 * k)).rg; float n3 = N.sample(s_rep, float3(a * 4, rc * 2.6, .5 * k)).r;
        dens += w * (n.x * .62 + n2.x * .45 + n3 * .28); fine += w * n2.y * n.y;
      }
      float edge = smoothstep(RI, RI + .7, rc) * smoothstep(RO, RO * .45, rc);
      float D = exp(-p.y * p.y / (hd * hd)) * edge * pow(sat(dens * 2.9 - 1.28), 2.2) * (1 + 1.4 * flare);
      if (D > .001) {
        float3 od = normalize(float3(p.z, 0, -p.x)); float b = min(.62, .72 / sqrt(rc - .9)), mu = dot(od, normalize(v));   // approaching side is brighter and bluer
        float dop = sqrt(1 - b * b) / (1 + b * mu) * sqrt(1 - 1.0 / rc);
        float heat = pow(RI / rc, .85) * 1.12 * pow(dop, 1.15) * (1 + .35 * flare) + .10 * fine;
        float3 e = blackbody(heat * .86) * pow(heat, 3.1) * dop * dop * (3.1 + 1.7 * flare) * (.35 + 1.9 * sat(fine));
        float k = D * 2.6 * ds / hd * .32; float tr = exp(-k); col += T * e * (1 - tr); T *= mix(tr, 1, .15);
      }
    }
    // --- the star and its stream
    if (nearS && dS < 2.6) {
      float n = N.sample(s_rep, p * .42 + float3(uS * 2.0 - t * .10, 0, t * .03)).r, n2 = N.sample(s_rep, p * 1.3 - float3(t * .13, 0, 0)).g;
      float body = smoothstep(1.05, .8, dS), wisp = exp(-dS * dS * .75) * pow(sat(n * 3.4 - 1.15), 1.5);
      float D = mix(body, wisp, shred * .92) * star;
      float hot = mix(2.0, 1.95 - .9 * smoothstep(.55, 1.0, 1 - uS) * sat(F.p0.w * .1), shred);
      float3 e = blackbody(hot) * mix(6.0, 2.6, shred) * (.25 + 1.5 * n2 * n2 + .3 * n);
      float k = D * ds / wS * mix(5.0, 1.0, shred); float tr = exp(-k); col += T * e * (1 - tr); T *= mix(tr, 1, .4 * shred);
      col += T * float3(.35, .55, 1.3) * exp(-max(dS - .9, 0.0) * 2.6) * .5 * ds * star * (1 - shred * .7);
    }
    // --- jets
    if (flare > .01) {
      float w = .22 + .085 * ay + .05 * sqrt(ay), x = rc / w;
      if (x < 2.6 && ay > .8) {
        float tw = atan2(p.z, p.x) / TAU; float n = N.sample(s_rep, float3(tw + ay * .06 - t * .22, ay * .10 - t * .55 * .45, x * .12)).r, kn = pow(.5 + .5 * sin(ay * 1.7 - t * 5.2), 4.0);
        float D = exp(-x * x * 1.1) * smoothstep(.8, 2.2, ay) * exp(-ay * .10) * sat(n * 2.4 - .55 + kn * .5) * smoothstep(0.0, 1.0, flare * 1.3 - ay * .035);
        col += T * mix(float3(.34, .44, 1.6), float3(1.1, 1.2, 1.7), exp(-x * x * 5)) * D * ds * 2.4 * flare / (.5 + w);
      }
    }
    if (T < .03) break;
  }
  if (!fell && T > .01) {
    float3 d = normalize(v); float2 uv = float2(atan2(d.z, d.x) / TAU, acos(clamp(d.y, -1.0, 1.0)) / PI); uv.x = fract(uv.x);
    col += T * (sky.sample(s_ty, uv, level(0)).rgb + starfield(d) + deepSky(d, F));
  }
  col *= pow(boost, 2.2) * mix(float3(1), float3(1.25, 1.0, .72), sat(1 - boost)) * mix(float3(1), float3(.82, 1.0, 1.3), sat(boost - 1)); return float4(min(col, 60.0), 1);
}

// ================================================================== hardware: real geometry, metal and paint, lit by the disk
struct SV { packed_float3 p; float mat; packed_float3 n; float ao; float2 uv; float2 id; };
struct Obj { float4x4 m; float4 k; };                                  // k.x: which object, k.y: size of one unit for panel lines
struct Lit { float4x4 sm; float4 L, Lc, B, Bc, m; float4 pl[4], pc[4]; };  // key light, bounce, m.x = shadows on, m.y = portal live, four work lamps
struct SO { float4 pos [[position]]; float3 w, n, o; float2 uv; float2 id [[flat]]; float mat [[flat]]; float ao; };
vertex SO hw_vs(uint i [[vertex_id]], constant Frame& F [[buffer(0)]], device const SV* V [[buffer(1)]], constant Obj& O [[buffer(2)]]) {
  SV v = V[i]; SO o; float4 w = O.m * float4(float3(v.p), 1); o.w = w.xyz; o.o = float3(v.p); o.n = (O.m * float4(float3(v.n), 0)).xyz; o.pos = F.vp * w; o.uv = v.uv; o.id = v.id; o.mat = v.mat; o.ao = v.ao; return o; }
vertex float4 hwsh_vs(uint i [[vertex_id]], constant float4x4& S [[buffer(0)]], device const SV* V [[buffer(1)]], constant Obj& O [[buffer(2)]]) { return S * (O.m * float4(float3(V[i].p), 1)); }
struct AoU { float4x4 s; float4 d; uint n, last, pad0, pad1; };
kernel void ao_add(device SV* V [[buffer(1)]], constant AoU& u [[buffer(0)]], device float2* A [[buffer(2)]], depth2d<float> sh [[texture(0)]], uint i [[thread_position_in_grid]]) {   // sky visibility, gathered from many depth views
  if (i >= u.n) return; float3 n = float3(V[i].n), p = float3(V[i].p) + n * .006; float c = dot(n, u.d.xyz); if (c > 0) { float4 q = u.s * float4(p, 1); float2 t = q.xy * float2(.5, -.5) + .5; constexpr sampler sc(filter::linear, compare_func::less_equal); A[i] += float2(c * sh.sample_compare(sc, t, q.z - .0012), c); }
  if (u.last) V[i].ao = A[i].y > 0 ? A[i].x / A[i].y : 1;
}
constexpr sampler s_sh(filter::linear, compare_func::less_equal, address::clamp_to_edge);
static float shade_sh(float3 w, float3 n, constant Lit& L, depth2d<float> sh, float2 px) {
  if (L.m.x < .5) return 1; float4 q = L.sm * float4(w + n * .0035, 1); float2 t = q.xy * float2(.5, -.5) + .5; if (any(abs(q.xy) > .995)) return 1; float a = h21(px) * TAU, s = 0, k = 1.0 / sh.get_width();
  for (int i = 0; i < 9; i++) { float r = sqrt((i + .5) / 9) * 2.6 * k, b = a + i * 2.39996; s += sh.sample_compare(s_sh, t + r * float2(cos(b), sin(b)), q.z - .0006); } return s / 9;
}
static float3 envm(float3 r, float rough, constant Lit& L, texture2d<float> sky) {
  float2 uv = float2(fract(atan2(r.z, r.x) / TAU), acos(clamp(r.y, -1.0, 1.0)) / PI); float3 c = sky.sample(s_ty, uv, level(1 + rough * 7)).rgb * 2.5 + float3(.006, .008, .014); float k = dot(r, L.L.xyz), w = .05 + rough * .5;
  c += L.Lc.rgb * (.55 * exp(-(1 - k) / (w * w + .02)) * exp(-pow(abs(r.y - L.L.y) / (w * .55 + .03), 2.0)) + .02 * smoothstep(-1.0, 1.0, k)); float b = dot(r, L.B.xyz); return c + L.Bc.rgb * smoothstep(L.B.w - rough * .5 - .02, L.B.w + rough * .4 + .02, b);
}
static float ggx(float nh, float a) { float a2 = a * a, d = nh * nh * (a2 - 1) + 1; return a2 / (PI * d * d + 1e-6); }
static float3 pbr(float3 alb, float metal, float rough, float3 n, float3 v, float sh, float ao, float3 w, constant Lit& L, texture2d<float> sky) {
  float3 f0 = mix(float3(.045), alb, metal), df = alb * (1 - metal); float nv = max(dot(n, v), .03), a = max(rough * rough, .012); float3 l = L.L.xyz, h = normalize(l + v); float nl = sat((dot(n, l) + .06) / 1.06), nh = sat(dot(n, h)), vh = sat(dot(v, h));
  float3 Fr = f0 + (1 - f0) * pow(1 - vh, 5.0); float k = (rough + 1) * (rough + 1) / 8, G = 1 / ((nl * (1 - k) + k) * (nv * (1 - k) + k) * 4); float3 c = (df / PI * 2.6 + Fr * min(ggx(nh, sqrt(a * a + .0025)) * G, 40.0)) * L.Lc.rgb * nl * sh;
  for (int i = 0; i < 4; i++) { float3 q = L.pl[i].xyz - w; float d2 = dot(q, q), nq = sat(dot(n, q / sqrt(d2 + 1e-8))); c += (df + Fr * .15) * L.pc[i].rgb * nq / (d2 + .004) * smoothstep(L.pl[i].w, 0.0, sqrt(d2)); }
  float3 Fe = f0 + (max(float3(1 - rough), f0) - f0) * pow(1 - nv, 5.0); c += df * ao * (envm(n, 1.0, L, sky) * .9 + L.Bc.rgb * .22 * sat(dot(n, L.B.xyz) * .6 + .4)); c += Fe * envm(reflect(-v, n), rough, L, sky) * ao * mix(1.0, sh * .6 + .4, .5); return c;
}
static float gline(float x, float w, float fw) { float d = abs(fract(x + .5) - .5); return smoothstep(w + fw, w, d) * sat(1 - fw * 2.2); }     // panel seam at whole numbers
fragment float4 hw_fs(SO in [[stage_in]], bool front [[front_facing]], constant Frame& F [[buffer(0)]], constant Obj& O [[buffer(2)]], constant Lit& L [[buffer(3)]], texture3d<float> N [[texture(0)]], texture2d<float> sky [[texture(1)]], depth2d<float> sh [[texture(2)]], texture2d<float> txt [[texture(3)]], texture2d<float> portal [[texture(4)]]) {
  float3 v = normalize(F.eye.xyz - in.w), n = normalize(in.n); int m = int(in.mat + .5); bool flip = dot(n, v) < 0; float2 uv = in.uv, fw = fwidth(uv); float t = F.t;
  float3 T = normalize(dfdx(in.w)), alb = .6, emi = 0; float met = 0, ro = .5, ao = in.ao; (void)T;
  float dirt = N.sample(s_rep, in.o * 2.3 + in.id.x * .13).r, fine = N.sample(s_rep, in.o * 19.0 + in.id.x).r; float3 bump = 0; float bs = 0;
  if (m == 4) {                                                        // photovoltaic blanket
    float2 c = uv / .0155; float2 w = fw / .0155; if (flip) n = -n; float cell = h21(floor(c)), ln = max(gline(c.x, .025, w.x), gline(c.y, .025, w.y)), bus = max(gline(c.x * 3 + .5, .03, w.x * 3) * .5, gline(uv.x / .124, .012, fw.x / .124));
    if (flip) { alb = mix(float3(.42, .22, .09), float3(.60, .50, .36), max(ln * .5, bus)); ro = .45; met = .25; } else { alb = mix(float3(.012, .016, .055) * (.7 + .7 * cell), float3(.34, .33, .31), max(ln * .5, bus)); ro = .16 + .10 * cell; met = .15; bs = .010; bump = float3(cell - .5, h21(floor(c) + 9) - .5, h21(floor(c) + 21) - .5); }
    float th = sat(-dot(n, L.L.xyz)); emi = L.Lc.rgb * float3(.30, .11, .025) * th * .10 * (1 - ln);
  } else if (m == 1 || m == 2) {                                       // crinkled foil blanket
    float3 q = in.o * 34 + in.id.x; float a = N.sample(s_rep, q).g; bump = float3(N.sample(s_rep, q + float3(.02, 0, 0)).g - a, N.sample(s_rep, q + float3(0, .02, 0)).g - a, N.sample(s_rep, q + float3(0, 0, .02)).g - a) * 5 * sat(1.2 - length(fw) * 90); bs = .42; float sm = max(gline(uv.x / .045, .02, fw.x / .045), gline(uv.y / .06, .015, fw.y / .06));
    alb = (m == 1 ? float3(.95, .62, .25) : float3(.80, .80, .82)) * (.82 + .3 * fine) * (1 - .45 * sm); met = .92; ro = .26 + .18 * dirt;
  } else if (m == 3) { alb = float3(.52, .53, .55) * (.75 + .4 * dirt); met = .75; ro = .42 + .2 * fine; }            // bare aluminium
  else if (m == 5) { float ln = max(gline(uv.x / .02, .06, fw.x / .02) * .35, gline(uv.y / .115, .015, fw.y / .115)); alb = float3(.82, .83, .84) * (1 - .45 * ln) * (.9 + .15 * dirt); ro = .38; }        // radiator
  else if (m == 6) { alb = float3(.020, .021, .024); ro = .55 + .2 * fine; }                                                // black baffle
  else if (m == 7) { float2 q = uv; float fr = max(abs(q.x), abs(q.y)); float on = step(in.id.y, .82); float3 room = mix(float3(1.0, .74, .44), float3(.62, .80, 1.0), step(.72, fract(in.id.y * 7.7))); float3 pr = in.o * 300; emi = room * on * (.8 + .6 * vnoise(pr)) * smoothstep(.98, .86, fr) * 1.9; alb = .03; ro = .08; met = 0; }
  else if (m == 8) { emi = float3(1.0, .90, .74) * 9; alb = .1; }
  else if (m == 9) { float b = in.id.y < 0 ? 1 : pow(.5 + .5 * sin(t * 2.6 + in.id.y * 6.28), 16.0); emi = (in.id.x < .5 ? float3(1.6, .35, .06) : in.id.x < 1.5 ? float3(.2, .7, 2.0) : float3(1.4)) * (.25 + 11 * b); alb = .05; }
  else if (m == 10) { float s = fract((uv.x + uv.y) / .016); alb = mix(float3(.03), float3(.85, .48, .05), smoothstep(.48, .52, s)); ro = .5; }   // hazard stripe
  else if (m == 11) { float r = length(uv); if (L.m.y > .5) { float2 sp = in.pos.xy / F.res; float3 c = portal.sample(s_lin, sp).rgb; float k = smoothstep(1.0, .90, r); return float4(c * k + envm(reflect(-v, n), .1, L, sky) * .2 * (1 - k), 1); } alb = .9; met = 1; ro = .04; }
  else if (m == 12) { alb = float3(.20, .17, .15) * (.6 + .6 * fine); met = .85; ro = .38; if (flip) { n = -n; emi = float3(.4, .7, 2.0) * .8 * in.id.y; } }
  else if (m == 13) { alb = float3(.80, .79, .77) * (.86 + .22 * fine); ro = .85; float3 q = in.o * 700; float a = N.sample(s_rep, q * .05).r; bump = float3(a - .5, N.sample(s_rep, q * .05 + .3).r - .5, N.sample(s_rep, q * .05 + .6).r - .5); bs = .55; }
  else if (m == 14) { alb = float3(1.0, .66, .22); met = 1; ro = .06; }
  else if (m == 15) { float2 c = uv / .010; float ln = max(gline(c.x, .03, fw.x / .010), gline(c.y, .03, fw.y / .010)); alb = float3(.030, .031, .034) * (.7 + .7 * h21(floor(c))) * (1 - .5 * ln); ro = .62; }
  else if (m == 17) { alb = float3(.86, .84, .80); met = 1; float3 q = in.o * 3; bump = float3(N.sample(s_rep, q).r - .5, N.sample(s_rep, q + .3).r - .5, N.sample(s_rep, q + .6).r - .5); bs = .10; ro = .12; float ln = max(gline(uv.x * 8, .006, fw.x * 8), gline(uv.y * 8, .006, fw.y * 8)); alb *= 1 - .4 * ln; emi = L.Lc.rgb * .05 * sat(-dot(n, L.L.xyz)); if (flip) n = -n; }
  else if (m == 19) { alb = float3(.36, .37, .39) * (.5 + 1.0 * dirt * fine * 2.2); ro = .9; bump = float3(fine - .5, N.sample(s_rep, in.o * 19.0 + .4).r - .5, N.sample(s_rep, in.o * 19.0 + .7).r - .5); bs = .55; if (in.id.y > .5) { alb = float3(.72, .78, .85) * (.6 + .7 * fine); ro = .35; } }     // rock, or ice
  else {                                                                // painted hull plates: 0 white, 16 pale grey, 18 dark grey, 20 habitat with windows, 21 lettering
    float pw = in.id.y > 0 ? in.id.y : .045; float2 c = uv / float2(pw, pw * .62); c.x += .5 * fmod(floor(c.y), 2.0); float2 fc = fw / float2(pw, pw * .62), id = floor(c), g = fract(c); float2 sb = g * float2(3, 2); float pl = h21(id + in.id.x), ln = max(gline(c.x, .012, fc.x), gline(c.y, .018, fc.y)), sl = max(gline(sb.x, .010, fc.x * 3), gline(sb.y, .012, fc.y * 2)) * step(.55, h21(id + 40));
    float2 rv = abs(fract(g * float2(16, 10)) - .5); float riv = smoothstep(.16, .08, length(rv - 0)) * step(.44, max(abs(g.x - .5), abs(g.y - .5))) * sat(1 - max(fc.x, fc.y) * 14);
    alb = (m == 18 ? float3(.16, .165, .175) : m == 16 ? float3(.42, .43, .45) : float3(.74, .735, .72)) * (.84 + .22 * pl) * (1 - .55 * ln) * (1 - .28 * sl) * (1 - .3 * riv); float st = smoothstep(.45, .75, N.sample(s_rep, float3(uv.x * 5, uv.y * 1.2, in.id.x)).r); alb *= mix(1.0, .74, st * .6) * (.88 + .24 * dirt); if (pl > .93) alb = mix(alb, float3(.20, .205, .22), .75); if (pl < .035 && m != 18) alb = float3(.62, .30, .07) * (1 - .5 * ln);
    ro = .42 + .22 * dirt + .1 * pl; met = pl > .93 ? .5 : .04; bump = float3(h21(id + 3) - .5, h21(id + 5) - .5, h21(id + 7) - .5); bs = .018;
    if (m == 20) { float2 w = uv / float2(.0135, 1); float rowA = min(abs(uv.y - .30), abs(uv.y - .70)); float2 q = float2(fract(w.x) - .5, rowA / .022); float2 wi = float2(floor(w.x), step(.5, uv.y)); float k = h21(wi + in.id.x), big = step(.18, h21(float2(floor(wi.x / 7), wi.y + 4))); float bx = max(abs(q.x) / .34, abs(q.y)); float aa = max(fw.x / .0135 * 2, fw.y / .022); float win = smoothstep(1 + aa, 1 - aa, bx) * big, frm = smoothstep(1.35 + aa, 1.35 - aa, bx) * big - win;
      float3 room = mix(float3(1.0, .72, .42), float3(.70, .84, 1.0), step(.8, k)) * (.55 + .9 * fract(k * 9.1)) * step(.22, fract(k * 5.3)); emi = room * win * 2.6; alb = mix(alb, float3(.02), win); ro = mix(ro, .08, win); alb *= 1 - .55 * sat(frm); }
  }
  if (m == 22) { float a = txt.sample(s_lin, uv).r; alb = mix(float3(.74, .735, .72), float3(.03, .05, .10), a); ro = .5; }
  if (flip && m != 4 && m != 17 && m != 12) n = -n;
  n = normalize(n + bump * bs); float s = shade_sh(in.w, normalize(in.n) * (dot(in.n, L.L.xyz) > 0 ? 1 : -1), L, sh, in.pos.xy);
  float3 c = pbr(alb, met, ro, n, v, s, ao * ao * .85 + .15 * ao, in.w, L, sky) + emi; return float4(c, 1);
}
fragment float4 bg_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], texture2d<float> a [[texture(0)]]) { return float4(mix(crisp(a, in.uv, float2(a.get_width(), a.get_height())), F.p7.rgb, F.p7.w), 1); }
// ---- soft lights: lamps, thrusters, stars. a: position, size; b: colour, kind (0 glow, 1 spiked star)
struct GI { float4 a, b; }; struct GO { float4 pos [[position]]; float2 q; float3 c [[flat]]; float k [[flat]]; };
vertex GO gl_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], device const GI* I [[buffer(1)]]) {
  GI g = I[i]; float2 q = float2(v == 1 || v == 2 || v == 4 ? 1 : -1, v == 2 || v == 4 || v == 5 ? 1 : -1); GO o; float4 p = F.vp * float4(g.a.xyz, 1); float w = max(p.w, 1e-4), px = 2.0 / F.res.y, s = g.a.w / length(F.up.xyz) / w, e = 1; float mn = 1.3 * px; if (s < mn) { e = s * s / (mn * mn); s = mn; } float mx = g.b.w > .5 ? 1.2 : .5; if (s > mx) { e *= mx / s; s = mx; }
  o.pos = float4(p.xy / w + q * float2(s / F.aspect, s), p.z / w, 1); if (p.w < .001) o.pos = float4(5, 5, 5, 1); o.q = q; o.c = g.b.rgb * e; o.k = g.b.w; return o; }
fragment float4 gl_fs(GO in [[stage_in]]) { float r = length(in.q); if (in.k > .5) return float4(in.c * spikes(in.q * .5, .006, 1.0) * smoothstep(1.0, .6, r), 0); return float4(in.c * (exp(-r * r * 9) + .25 * exp(-r * 5)) * smoothstep(1.0, .7, r), 0); }
// ================================================================== the deep field, flown through
struct DI { float4 a, n, h; }; struct DO { float4 pos [[position]]; float2 q; float4 h [[flat]]; float k [[flat]]; float inc [[flat]]; };
fragment float4 deep_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2); float3 d = normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y); float px = 2 * length(F.up.xyz) / F.res.y;
  float3 cl = normalize(F.p0.xyz); float a = acos(clamp(dot(d, cl), -1.0, 1.0)), E = .135 * F.p0.w; float3 ld = d; if (E > .001) { float b = a - E * E / max(a, .012); float3 ax = normalize(d - cl * dot(d, cl) + 1e-6); ld = cl * cos(b) + ax * sin(b); }     // a cluster in the middle bends what lies behind it
  float mag = E > .001 ? min(1 / abs(1 - pow(E / max(a, .01), 4.0)), 2.2) : 1; float3 c = galaxies(ld, .80) * (.6 + .4 * mag); c += galaxies(normalize(ld.yzx + .13), .6) * .5 * mag; c += float3(.0010, .0011, .0018);
  c += float3(1.0, .75, .5) * exp(-a * 22) * .05 * F.p0.w; c += bigStars(d, 4, .30, px) * .9; return float4(c, 1);
}
vertex DO dg_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], device const DI* I [[buffer(1)]]) {
  DI g = I[i]; float2 q = float2(v == 1 || v == 2 || v == 4 ? 1 : -1, v == 2 || v == 4 || v == 5 ? 1 : -1); float3 n = g.n.xyz, a = normalize(cross(n, abs(n.y) > .9 ? float3(1, 0, 0) : float3(0, 1, 0))), b = cross(n, a), w = g.a.xyz + (a * q.x + b * q.y) * g.a.w; if (g.h.x < .30) w = g.a.xyz + (normalize(F.right.xyz) * q.x + normalize(F.up.xyz) * q.y * mix(.6, 1.0, g.h.y)) * g.a.w * .7;
  DO o; o.pos = F.vp * float4(w, 1); o.q = q; o.h = g.h; float d = length(g.a.xyz - F.eye.xyz); o.k = g.n.w * smoothstep(1.2, 4.0, d) * smoothstep(75.0, 45.0, d); o.inc = abs(dot(n, normalize(g.a.xyz - F.eye.xyz))); return o; }
fragment float4 dg_fs(DO in [[stage_in]]) { float3 c = galaxy(in.q, in.h, 1); return float4(c * in.k * mix(1.7, .9, in.inc), 0); }
// ---- one galaxy made of suns: p: radius, angle, height, seed
struct PO { float4 pos [[position]]; float2 q; float3 c [[flat]]; };
vertex PO sun_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], device const GI* I [[buffer(1)]], constant Obj& O [[buffer(2)]]) {
  GI g = I[i]; float r = g.a.x, th = g.a.y + fmod(F.t, 278.0) * .022; float4 p = F.vp * (O.m * float4(r * cos(th), g.a.z, r * sin(th), 1)); float2 q = float2(v == 1 || v == 2 || v == 4 ? 1 : -1, v == 2 || v == 4 || v == 5 ? 1 : -1); PO o; float w = max(p.w, 1e-3), px = 2.0 / F.res.y, s = g.a.w * O.k.y / length(F.up.xyz) / w, e = 1, mn = 1.25 * px, mx = g.b.w > .5 ? .7 : .012; if (s < mn) { e = s * s / (mn * mn); s = mn; } if (s > mx) { e = mx / s; s = mx; }
  o.pos = float4(p.xy / w + q * float2(s / F.aspect, s), .5, 1); if (p.w < .02) o.pos = float4(5, 5, 5, 1); o.q = q; o.c = g.b.rgb * e * O.k.x * (g.b.w > .5 ? smoothstep(.02, 1.4, p.w) : 1); return o; }
fragment float4 sun_fs(PO in [[stage_in]]) { float r = dot(in.q, in.q); return float4(in.c * exp(-r * 4.5) * smoothstep(1.0, .6, r), 0); }
// ================================================================== a stellar nursery: pillars of gas, lit and eroded by a young cluster
static float capD(float3 p, float3 a, float3 b, float ra, float rb) { float3 q = p - a, d = b - a; float h = sat(dot(q, d) / dot(d, d)); return length(q - d * h) - mix(ra, rb, h); }
static float smn(float a, float b, float k) { float h = sat(.5 + .5 * (b - a) / k); return mix(b, a, h) - k * h * (1 - h); }
static float pillars(float3 p, texture3d<float> N, int hi) {
  float3 w = float3(N.sample(s_rep, p * .055 + .1).r, N.sample(s_rep, p * .055 + .43).r, N.sample(s_rep, p * .055 + .77).r) - .47; float3 q = p + w * float3(2.6, 1.4, 2.6);
  float d = capD(q, float3(-1.9, 3.0, -.6), float3(-3.1, -8, .2), .62, 1.9); d = smn(d, capD(q, float3(-1.1, 2.3, -.4), float3(-2.6, -2, 0), .34, .9), .5); d = smn(d, capD(q, float3(1.3, 1.1, .8), float3(.9, -8, .6), .42, 1.5), .5); d = smn(d, capD(q, float3(3.5, -.3, -1.0), float3(3.0, -8, -.6), .36, 1.5), .5); d = smn(d, length(q - float3(.3, 3.6, -2.2)) - .16, .2); d = smn(d, length(q - float3(2.3, 2.3, -.8)) - .13, .2); d = smn(d, capD(q, float3(-7, -1.0, -5), float3(-7.5, -8, -5), .7, 2.2), .6); d = smn(d, q.y + 5.4, 1.5);
  if (d > 1.1) return 0; float n = N.sample(s_rep, p * float3(.16, .11, .16)).r * .55 + N.sample(s_rep, p * .41 + .2).r * .30; n += (hi ? N.sample(s_rep, p * 1.13 + .5).r : .5) * .17; if (hi) n += (N.sample(s_rep, p * .30).g - .6) * .12;
  return sat((-d * 1.05 + (n - .52) * 3.5) * 2.6);
}
fragment float4 neb_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], texture3d<float> N [[texture(0)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2); float3 d = normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y), e = F.eye.xyz, L = F.p0.xyz, col = 0; float T = 1; int steps = int(F.p1.x); float jit = fract(52.9829189 * fract(dot(in.pos.xy, float2(.06711056, .00583715))) + fract(F.t * 7.13)), t = .15 + jit * .2;
  for (int i = 0; i < steps && T > .02 && t < 34; i++) {
    float3 p = e + d * t; float ds = .10 + t * .021; float D = pillars(p, N, t < 16); float3 l = L - p; float ll = length(l); l /= ll;
    if (D > .004) { float a = pillars(p + l * .22, N, 0), b = pillars(p + l * .75, N, 0), lit = exp(-(a * 1.5 + b * 1.9)); float fall = 60 / (ll * ll + 16); float skin = lit * smoothstep(.75, .05, D);
      float3 c = float3(1.05, .40, .13) * lit * 1.1 + float3(.085, .030, .018) + mix(float3(.55, .78, .75), float3(.95, .80, .58), sat(p.y * .15 + .4)) * skin * 2.3; float k = D * ds * 5.0, tr = exp(-k); col += T * c * fall * .62 * (1 - tr); T *= tr; }
    float hz = N.sample(s_rep, p * .045 + .3).r, h2 = N.sample(s_rep, p * .13 + hz * .5 + .6).r, g = sat(hz * 3.4 - 1.30) * (.25 + h2 * 1.5); float3 hc = mix(float3(.045, .17, .20), float3(.10, .20, .42), smoothstep(-2.0, 7.0, p.y)) + float3(.30, .06, .10) * sat(h2 * 3.2 - 1.45) * 1.9; g *= .25 + .75 * smoothstep(3.0, 13.0, t); float hk = g * ds * .035; col += T * hc * g * g * ds * .060 * (1 + 12 / (ll * ll * .12 + 3)); T *= exp(-hk); t += ds * (D > .004 ? 1.0 : 1.35);
  }
  return float4(col, T);
}
fragment float4 nebc_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], texture2d<float> a [[texture(0)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2); float3 d = normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y); float px = 2 * length(F.up.xyz) / F.res.y; float4 v = a.sample(s_lin, in.uv);
  float3 c = v.rgb + v.a * (float3(.010, .030, .036) + starfield(d) * .6 + bigStars(d, 6, .35, px) * .8 + bigStars(d.yzx, 11, .4, px) * .5); return float4(c, 1); }
fragment float4 taan_fs(FSQ in [[stage_in]], constant TA& u [[buffer(0)]], texture2d<float> a [[texture(0)]], texture2d<float> h [[texture(1)]]) {
  int2 p = int2(in.pos.xy), R = int2(a.get_width(), a.get_height()); float4 c = a.read(uint2(p)), lo = c, hi = c; for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float4 q = a.read(uint2(clamp(p + int2(x, y), int2(0), R - 1))); lo = min(lo, q); hi = max(hi, q); } return mix(c, clamp(h.read(uint2(p)), lo, hi), u.k); }
// ================================================================== a ringed giant, its moons and a comet
static float ringD(float r) {                                            // how thick the rings are at a radius
  if (r < 1.24 || r > 2.42) return 0; float a = vnoise(float3(r * 26, 1, 0)) * .5 + vnoise(float3(r * 90, 2, 0)) * .36 + vnoise(float3(r * 310, 3, 0)) * .24; a = smoothstep(.22, .82, a) * 1.1; float b = smoothstep(1.24, 1.34, r) * .30 + smoothstep(1.52, 1.56, r) * .75; b *= 1 - .96 * smoothstep(1.945, 1.955, r) * smoothstep(2.035, 2.025, r); b *= mix(1.0, .62, smoothstep(2.02, 2.04, r)); b *= 1 - .9 * smoothstep(.007, .003, abs(r - 2.215)); return sat(b * (.35 + 1.1 * a)) * smoothstep(2.42, 2.40, r); }
static float2 sph(float3 o, float3 d, float r) { float b = dot(o, d), c = dot(o, o) - r * r, D = b * b - c; if (D < 0) return -1; D = sqrt(D); return float2(-b - D, -b + D); }
static float craters(float3 p) { float h = 0, a = 1; for (int k = 0; k < 4; k++) { float3 g = floor(p), f = fract(p); float m = 9, z = 0; for (int i = 0; i < 27; i++) { float3 o = float3(i % 3, (i / 3) % 3, i / 9) - 1, r = h33(g + o + k * 13.0), q = o + r - f; float d = length(q) / (.25 + .45 * r.x); if (d < m) { m = d; z = r.y; } } h += a * (smoothstep(.0, .85, m) * .9 - .9 + .35 * exp(-pow((m - .95) * 6, 2.0))) * step(.35, z); p = p * 2.1 + 5.3; a *= .5; } return h; }
fragment float4 ring_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], texture3d<float> N [[texture(0)]], texture2d<float> sky [[texture(1)]], constant float4* M [[buffer(1)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2); float3 d = normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y), o = F.eye.xyz, S = F.p0.xyz, Sc = float3(3.6, 3.3, 2.9); float px = 2 * length(F.up.xyz) / F.res.y, warp = F.p1.x;
  float2 uv = float2(fract(atan2(d.z, d.x) / TAU), acos(clamp(d.y, -1.0, 1.0)) / PI); float3 c = (sky.sample(s_ty, uv, level(0)).rgb * .8 + starfield(d) + galaxies(d, .5) * .35 + bigStars(d, 5, .4, px) * .8) * (1 - .8 * warp);
  if (warp > .001) { float3 f = normalize(F.fwd.xyz); float mu = dot(d, f); float2 q = float2(dot(d, normalize(F.right.xyz)), dot(d, normalize(F.up.xyz))); float an = atan2(q.y, q.x) * 520 / TAU, h = h11(floor(an) + 700), rr = length(q) / max(mu, .05); float z = fract(h * 7 + F.t * (.7 + h) - .35 / (rr + .05) * .25); c += mix(float3(.7, .85, 1.5), float3(1.4, 1.1, .8), fract(h * 31)) * smoothstep(.5, .1, abs(fract(an) - .5)) * pow(z, 5.0) * smoothstep(.03, .5, rr) * warp * step(.62, h) * 4; }
  float2 hp = sph(o, d, 1); bool hit = hp.x > 0; float sd = sat(dot(d, S)); float occ = hit ? 0 : 1, tn = 1e6;
  c += occ * Sc * (smoothstep(.99990, .99996, sd) * 60 + pow(sd, 3000.0) * 4 + pow(sd, 220.0) * .5 + pow(sd, 18.0) * .05); { float2 q = float2(dot(d - S, normalize(F.right.xyz)), dot(d - S, normalize(F.up.xyz))); if (sd > .5) c += occ * spikes(q, .0028, 2.6) * float3(1.0, .93, .82) * .9; }
  // comet: a bright head, a straight blue ion tail and a curved dust tail
  { float3 h = M[4].xyz; for (int k = 0; k < 2; k++) { float3 ax = normalize(-S + (k ? float3(.0, .10, .28) : float3(0))); float len = k ? 1.7 : 2.6; float3 w0 = o - h; float b = dot(d, ax), dd = dot(d, w0), e = dot(ax, w0), den = max(1 - b * b, 1e-3), tt = clamp((e - b * dd) / den, 0.0, len), ts = max(tt * b - dd, 0.0); float q = length(o + d * ts - (h + ax * tt)), wd = (k ? .02 + .17 * tt : .012 + .055 * tt); if (!hit) c += (k ? float3(1.0, .82, .58) * .42 : float3(.30, .62, 1.4) * .50) * exp(-q * q / (wd * wd)) * exp(-tt * (k ? 1.8 : 1.2)) * (k ? 1.0 : .75 + .5 * vnoise(float3(tt * 14 - F.t * 1.5, q * 60, 1))) * (.02 / (wd * .5 + .015) + .25); } float3 r = h - o; float q = length(cross(r, d)); if (dot(r, d) > 0 && !hit) c += float3(.75, 1.0, .95) * (.00006 / (q * q + .00002) + .05 * exp(-q * 40)); }
  // moons
  for (int k = 0; k < 4; k++) { float2 h = sph(o - M[k].xyz, d, M[k].w); if (h.x > 0 && h.x < tn && !(hit && hp.x < h.x)) { tn = h.x; float3 n = (o + d * h.x - M[k].xyz) / M[k].w, q = n * 3 + k * 7; float det = h.x * px / M[k].w; float a = craters(q), ax = craters(q + float3(.02, 0, 0)), ay = craters(q + float3(0, .02, 0)), az = craters(q + float3(0, 0, .02)); float3 nn = normalize(n - (float3(ax, ay, az) - a) * (k == 1 ? 1.6 : 3.4) * sat(.03 / max(det, .001))); float b = N.sample(s_rep, n * .8 + k * .3).r, b2 = N.sample(s_rep, n * 2.6).g;
      float3 al = k == 0 ? float3(.42, .40, .38) * (.55 + b) : k == 1 ? mix(float3(.72, .80, .88), float3(.50, .30, .20), smoothstep(.70, .88, b2)) : k == 2 ? mix(float3(.75, .62, .22), float3(.32, .14, .06), smoothstep(.40, .62, b)) : float3(.30, .29, .31) * (.6 + b); float nl = sat(dot(nn, S)) * smoothstep(-.03, .10, dot(n, S)); float3 v = al * (Sc * nl + float3(.012, .010, .008) + float3(.10, .08, .055) * sat(dot(n, normalize(-M[k].xyz)) * .7 + .3)); if (k == 2) v += float3(2.4, .55, .06) * smoothstep(.77, .82, b2) * (1 - nl) * smoothstep(.55, .65, b); c = v; } }
  if (hit) { tn = hp.x; float3 n = o + d * hp.x; float la = n.y; float3 q = n; q.xz = rot(F.t * .02) * q.xz; float w1 = N.sample(s_rep, q * float3(.7, 2.2, .7)).r - .47, w2 = N.sample(s_rep, q * float3(2.2, 5.5, 2.2) + w1 * .7).r - .47, w3 = N.sample(s_rep, q * float3(6, 13, 6) + w2 * .6).r - .47; float y = la + w1 * .035 + w2 * .022 + w3 * .008;
    float b1 = .5 + .5 * sin(y * 21), b2 = .5 + .5 * sin(y * 47 + 1.3), b3 = vnoise(float3(y * 60, 0, 4)); float3 al = mix(float3(.80, .60, .37), float3(.42, .25, .15), b1 * .85); al = mix(al, float3(.92, .84, .68), b2 * .40); al = mix(al, float3(.48, .52, .55), smoothstep(.62, .95, abs(la))); al *= .72 + .42 * b3 + w3 * .9; float2 so = float2(atan2(q.z, q.x) - .8, la + .36); so = float2(so.x * .8, so.y * 2.2); float st = length(so); al = mix(al, float3(.80, .40, .24) * (.8 + .5 * sin(st * 70 + atan2(so.y, so.x) * 2)), smoothstep(.17, .10, st) * .7);
    float nl = dot(n, S), day = smoothstep(-.06, .28, nl) * sat(nl * .9 + .1); float sh = 1; { float t = -n.y / S.y; if (t > 0) { float3 r = n + S * t; sh = 1 - .88 * ringD(length(r.xz)); } } float3 v = al * (Sc * day * sh); float rl = sat(-sign(S.y) * n.y); v += al * float3(.10, .085, .060) * (.3 + rl) * smoothstep(.3, -.2, nl) * .35; float rim = pow(1 - sat(dot(n, -d)), 3.5); v += float3(.95, .74, .45) * rim * (smoothstep(-.30, .15, nl) * .8 + pow(sat(dot(d, S)), 6.0) * 1.6); c = v; }
  else { float b = -dot(o, d); if (b > 0) { float3 q = o + d * b; float h = length(q) - 1; float gl = exp(-h * 110) * pow(sat(dot(d, S) * .5 + .5), 5.0) * smoothstep(-.7, .4, dot(normalize(q), S) + .5); c += float3(1.0, .70, .40) * gl * 3.2; } }
  // rings: lit, back-lit, and cut by the planet's shadow
  { float t = -o.y / d.y; if (t > 0 && t < tn) { float3 p = o + d * t; float r = length(p.xz), w = t * px / max(abs(d.y), .02); float D = 0; for (int i = 0; i < 5; i++) D += ringD(r + (i - 2) * w * .45) / 5; if (D > .001) { float2 sp = sph(p, S, 1); float sh = sp.y > 0 && sp.x > -1 ? smoothstep(.985, 1.0, length(p + S * -dot(p, S))) : 1; float mu = dot(d, S); float same = smoothstep(-.035, .035, o.y * sign(S.y)); float op = (1 - exp(-D * 2.2 / max(abs(d.y), .12) * .55)) * smoothstep(.02, .22, t); float3 al = mix(float3(.80, .68, .52), float3(.90, .84, .76), vnoise(float3(r * 19, 7, 0))); float gr = .82 + .36 * N.sample(s_rep, float3(p.xz * 9, .3)).r * smoothstep(1.5, .3, t); al *= mix(float3(.62, .50, .40), float3(1), smoothstep(.15, .8, D)); float lit = mix(.05 * exp(-D * 1.6) + .22 * D * exp(-D * 3.0), .06 + .17 * D, same); lit += pow(sat(mu), 9.0) * .45 * exp(-D * 1.6); float3 v = al * Sc * lit * sh * gr + al * float3(.05, .04, .028) * (1 - sh); c = c * (1 - op) + v * op; } } }
  return float4(c, 1);
}
