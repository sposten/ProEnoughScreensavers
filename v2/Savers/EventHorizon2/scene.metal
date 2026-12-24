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
// ------------------------------------------------------------------ a ring ship, lit by the disk
static float shipD(float3 q) {                                   // q: ship space, ring in the xz plane, radius 1
  float a = atan2(q.z, q.x), n = 12, s = TAU / n, k = (floor(a / s) + .5) * s; float3 m = q; float c = cos(k), z = sin(k); m.xz = float2(q.x * c + q.z * z, -q.x * z + q.z * c); m.x -= 1;
  float3 b = abs(m) - float3(.085, .070, .165); float mod_ = length(max(b, 0.0)) + min(max(b.x, max(b.y, b.z)), 0.0) - .012;
  float2 t = float2(length(q.xz) - 1, q.y); float rim = max(abs(t.x) - .03, abs(t.y) - .03);
  float3 h = abs(q) - float3(.10, .20, .10); float hub = length(max(h, 0.0)) + min(max(h.x, max(h.y, h.z)), 0.0); float2 aq = abs(q.x) > abs(q.z) ? float2(q.z, q.y) : float2(q.x, q.y); float sp = max(length(aq) - .022, length(q.xz) - 1);
  return min(min(mod_, rim), min(hub, sp));
}
static float3 shipCol(float3 q, float3 v, float3 L, float t) {
  float e = .004; float d = shipD(q); float3 n = normalize(float3(shipD(q + float3(e, 0, 0)) - d, shipD(q + float3(0, e, 0)) - d, shipD(q + float3(0, 0, e)) - d));
  float a = atan2(q.z, q.x) * 12 / TAU, f = fract(a), r = length(q.xz); float pan = .75 + .25 * step(.08, fract(a * 6)) * step(.1, fract(q.y * 40)); float nl = sat(dot(n, L));
  float3 c = float3(.62, .60, .58) * pan * (float3(3.4, 2.2, 1.3) * nl + float3(.050, .085, .16)) + float3(3, 2, 1.2) * pow(sat(dot(reflect(v, n), L)), 30.0) * .8;
  float win = step(.30, f) * step(f, .70) * step(abs(q.y), .018) * step(1.0, r) * step(.35, fract(a * 14)); c += float3(1.5, 1.05, .55) * win * 2.2;
  c += float3(.4, .8, 2.0) * smoothstep(.03, .0, abs(q.y - .2) + max(r - .05, 0.0)) * 6 * pow(.5 + .5 * sin(t * 3), 8.0); return c;
}
// ------------------------------------------------------------------ an ocean world with one standing wave
static float3 worldCol(float3 n, float3 v, float3 L, float t, float3 pc) {
  float3 q = n; q.xz = rot(t * .045) * q.xz; float w = fbm(q * float3(18, 34, 18) + float3(0, t * .15, 0), 5), cl = smoothstep(.44, .70, fbm(q * float3(2.2, 4.6, 2.2) + fbm(q * 3.1 + 3, 5) * 2.6, 7));
  float ridge = pow(sat(1 - abs(q.y - .22 + .03 * sin(q.x * 3)) * 24), 3.0) * smoothstep(-.2, .5, q.x); float3 nn = normalize(n + (w - .5) * .03); float nl = dot(nn, L), day = smoothstep(-.12, .35, nl);
  float3 c = mix(float3(.010, .055, .10), float3(.05, .17, .20), w) * 2.0 * day + float3(1, .85, .7) * pow(sat(dot(reflect(v, nn), L)), 24.0) * 2.4 * day; c += float3(.55, .75, .85) * ridge * day * 1.2; c = mix(c, float3(1.0, .82, .66) * (day * 1.5 + .008), cl * .85);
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
  float shipR = F.p4.w; float3 Lw = normalize(-F.p3.xyz), Ls = normalize(-F.p4.xyz + float3(0, .4, 0));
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
    if (shipR > 0) { float3 o = p - F.p4.xyz; float bd = length(o) - shipR * 1.25; if (bd < 0) {
        float3 q; float3 ay = normalize(float3(.25, .9, .35)), ax = normalize(cross(ay, float3(0, 0, 1))), az = cross(ax, ay); q = float3(dot(o, ax), dot(o, ay), dot(o, az)) / shipR; float sp = t * .5; q.xz = rot(sp) * q.xz; float sd = shipD(q) * shipR;
        if (sd < .0012) { float3 vv = normalize(v), vs = float3(dot(vv, ax), dot(vv, ay), dot(vv, az)), ls = float3(dot(Ls, ax), dot(Ls, ay), dot(Ls, az)); vs.xz = rot(sp) * vs.xz; ls.xz = rot(sp) * ls.xz; col += T * shipCol(q, vs, ls, t); T = 0; break; }
        ds = min(ds, max(sd * .85, .0008)); first = 0; } else ds = min(ds, bd + .003); if (bd < .5) first = 0; }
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
    col += T * (sky.sample(s_ty, uv, level(0)).rgb + starfield(d));
  }
  col *= pow(boost, 2.2) * mix(float3(1), float3(1.25, 1.0, .72), sat(1 - boost)) * mix(float3(1), float3(.82, 1.0, 1.3), sat(boost - 1)); return float4(min(col, 60.0), 1);
}
