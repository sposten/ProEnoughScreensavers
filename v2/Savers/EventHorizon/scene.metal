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
fragment float4 hole_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], constant float4* S [[buffer(1)]], texture3d<float> N [[texture(0)]], texture2d<float> sky [[texture(1)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2);
  float3 p = F.eye.xyz, v = normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y);
  float flare = F.p0.x, star = F.p0.y, shred = F.p0.z, t = F.t;
  float3 hv = cross(p, v); float h2 = dot(hv, hv);
  float jit = fract(52.9829189 * fract(dot(in.pos.xy, float2(.06711056, .00583715))) + fract(F.t * 7.13));
  float3 col = 0; float T = 1; bool fell = false;
  // bounding sphere of the debris: skip the capsule tests when far from it
  float3 bc = 0; for (int i = 0; i < NS; i += 3) bc += S[i].xyz / 7; float br = 0; for (int i = 0; i < NS; i++) br = max(br, length(S[i].xyz - bc)); br += 1.6; float yb = 0; for (int i = 0; i < NS; i++) yb = max(yb, abs(S[i].y) + 2.6 * S[i].w);
  const float RI = 2.6, RO = 12.0; int steps = int(F.p1.x); float first = 1;
  for (int i = 0; i < steps; i++) {
    float r2 = dot(p, p), r = sqrt(r2);
    if (r < 1.0) { fell = true; break; }
    if (r > 34 && dot(p, v) > 0) break;
    float rc = length(p.xz), hd = .045 * rc + .05, ay = abs(p.y);
    float ds = max(.07 * r, .035) * (r > 8 ? 1.6 : 1.0);
    if (rc > RI - .4 && rc < RO + 1) ds = min(ds, max(.50 * hd, (ay - 2.0 * hd) * .7 + .1));
    bool nearS = star > .001 && ay < yb + .3 && length(p - bc) < br; float dS = 1e3, wS = 1, uS = 0;
    if (nearS) {
      for (int k = 0; k < NS - 1; k++) { float3 a = S[k].xyz, ab = S[k + 1].xyz - a, ap = p - a; float q = sat(dot(ap, ab) / max(dot(ab, ab), 1e-6)); float w = mix(S[k].w, S[k + 1].w, q), d = length(ap - ab * q) / w; if (d < dS) { dS = d; wS = w; uS = (k + q) / (NS - 1); } }
      ds = min(ds, max((dS - 2.4) * wS * .75, .20 * wS));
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
    col += T * (sky.sample(s_ty, uv, level(0)).rgb + starfield(d));
  }
  return float4(min(col, 60.0), 1);
}
