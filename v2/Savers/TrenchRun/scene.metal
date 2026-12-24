static void deform(thread float3& w, thread float3& n, Vtx v, float4 a, constant Frame& F) { if (F.p0.x < .5) { float2 d = w.xz - F.eye.xz; w.y -= dot(d, d) / 5200.0; } }      // the moon is small: the ground falls away
static float2 planar(float3 w, float3 n) { float3 a = abs(n); return a.y > .6 ? w.xz : a.x > .6 ? w.zy : w.xy; }
static float groove(float2 u, float2 s, float r, thread float& id) {      // staggered rectangular plates; 1 inside a seam
  float row = floor(u.y / s.y); u.x += h11(fmod(abs(row), 911.0) + r * 77) * s.x; float2 q = u / s, c = floor(q), f = fract(q), e = min(f, 1 - f) * s, w = fwidth(u) + .012; id = h21(fmod(abs(c), 733.0) + r * 31); return 1 - smoothstep(.02, .02 + max(w.x, w.y), min(e.x, e.y));
}
static float3 material(SV in, float3 n, float3 v, float dist, constant Frame& F, constant StageU& S, ShTex sh, texture2d<float> mir) {
  if (in.mat > .5 && in.mat < 1.5) return in.c.rgb * in.c.w * (.85 + .15 * sin(F.t * 9 + in.w.z));
  if (in.mat > 2.5) return lit(in.w, n, v, in.c.rgb, .05, .30, 1, in.pos.xy, S, sh) + pow(1 - sat(dot(n, v)), 4.0) * float3(.25, .4, .7);
  if (in.mat > 1.5) {
    float id; float2 u = planar(in.o * 2.0, normalize(abs(in.n)) ); float gr = groove(in.o.xz * 1.6, float2(.7, 1.3), .3, id); (void)u; float3 a = in.c.rgb * .55 * (.82 + .3 * id) * (1 - .55 * gr); a *= .75 + .35 * fbm(in.o * 3 + in.a.w, 3); float rim = pow(1 - sat(dot(n, v)), 3.0);
    return lit(in.w, n, v, a, .32, .10, 1, in.pos.xy, S, sh) + rim * float3(.05, .09, .18);
  }
  float2 u = planar(in.w, n); float lod = sat(1.25 - dist / 190), i1, i2; float g1 = groove(u, float2(5.3, 2.3), in.ex, i1), g2 = groove(u * 1.0 + 7, float2(1.7, .46), in.ex + .4, i2);
  float grime = fbm(float3(u * .55, in.ex * 9), 4), streaks = vnoise(float3(u.x * 2.2, u.y * .18, 3)); float3 a = in.c.rgb * .42 * (.70 + .60 * i1) * (1 + (.34 * i2 - .17) * lod) * mix(1.0, .55 + .75 * grime, .8); a *= mix(1.0, .7 + .5 * streaks, .5 * step(abs(n.y), .5));
  a *= 1 - (.50 * g1 + .26 * g2 * lod) * sat(1.4 - dist / 260); if (i1 > .955) a = mix(a, float3(.42, .17, .05), .6); else if (i1 < .03) a = mix(a, float3(.08, .17, .33), .6);
  float ao = .55 + .45 * sat(in.w.y / 7) ; float3 c = lit(in.w, n, v, a, mix(.35, .75, i2), .05 + .06 * i1, ao, in.pos.xy, S, sh);
  // ports and running lights
  float2 q = u / float2(.42, .62), ci = floor(q), cf = abs(fract(q) - .5); float on = step(.90, h21(fmod(abs(ci), 517.0) + floor(i1 * 90))) * step(.55, i1) * step(abs(n.y), .5); float aa = max(fwidth(q.x), fwidth(q.y)); float m = smoothstep(.24 + aa, .24 - aa, max(cf.x, cf.y)); m = mix(m, .22, sat(aa * 1.6 - .5));
  c += mix(float3(1.3, .82, .38), float3(.5, .85, 1.5), step(.6, h21(ci + 3))) * on * m * 2.6; return c;
}
static float stars(float3 d, float sc, float th) { float3 q = d * sc, i = floor(q), f = fract(q) - .5; float h = h31(i); if (h < th) return 0; float3 o = (h33(i) - .5) * .6; return smoothstep(.12, .0, length(f - o)) * pow((h - th) / (1 - th), 3.0); }
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float3 c = 0; float s = F.p2.y; float jump = max(F.p0.z, F.p0.w), away = F.p0.x;
  float3 ax = away > .5 ? float3(0, 0, 1) : float3(0, 0, -1);
  if (jump > .001) {                                            // stars smear into the jump
    float r = acos(clamp(dot(d, ax), -1.0, 1.0)), a = atan2(d.y, d.x) / TAU + .5; for (int k = 0; k < 3; k++) { float n = 90 * (k + 1), id = floor(a * n), h = h11(id * 1.7 + k * 31), h2 = h11(id * 3.1 + k * 7); float x = abs(fract(a * n) - .5); float z = fract(h2 + F.t * (.6 + h) * .9) ; float rr = .04 + z * 1.6, len = .02 + jump * jump * 1.4; c += mix(float3(.5, .75, 1.6), float3(1.3, 1.1, 1), h) * smoothstep(.5, .0, x) * smoothstep(rr + .02, rr, r) * smoothstep(rr - len, rr, r) * h * (1 + 2.4 * jump); } c *= smoothstep(0.0, .3, jump); c += float3(.7, .9, 1.4) * pow(jump, 6.0) * 1.2;
  }
  float3 b = float3(stars(d, 160, .985)) * 3.4 + stars(d, 300, .988) * 1.3; float neb = fbm(d * 2.6 + 4, 6), n2 = fbm(d * 5 + neb * 3, 5); b += (float3(.05, .12, .30) * pow(neb, 2.0) + float3(.30, .13, .06) * pow(n2, 4.0) * 2.2) * smoothstep(.25, .8, neb) * 1.4;
  // a ringed giant over the horizon
  float3 pd = normalize(float3(-.52, .42, -.78)); float mu = dot(d, pd), R = .23; if (mu > .5) { float3 X = normalize(cross(pd, float3(.25, 1, .1))), Y = cross(X, pd); float2 q = float2(dot(d, X), dot(d, Y)) / R; float r = length(q), e = .008;
    float2 rq = float2(q.x, q.y * 3.6 + q.x * .5); float rr = length(rq); bool front = rq.y < 0; float ring = smoothstep(1.35, 1.40, rr) * smoothstep(2.35, 2.25, rr) * (.35 + .65 * vnoise(float3(rr * 26, 1, 2))) * (1 - .8 * smoothstep(.02, .0, abs(rr - 1.86)));
    float disk = smoothstep(1 + e, 1 - e, r); if (disk > 0) { float z = sqrt(max(1 - r * r, 0.0)); float3 n = X * q.x + Y * q.y - pd * z; float lat = q.y * 1.0 + q.x * .14; float w = fbm(float3(q.x * 1.6 + lat * 2, lat * 9, 3) + fbm(float3(q * 3, 1), 4) * .9, 5); float3 pc = mix(float3(.62, .36, .20), float3(.86, .74, .60), w) * mix(float3(1), float3(.35, .5, .85), .45); float nl = smoothstep(-.12, .9, dot(n, S.sun.xyz)); b = mix(b, pc * nl * 1.9 + float3(.15, .3, .7) * pow(1 - z, 3.0) * nl * 1.4, disk); }
    if (front || disk < .5) b += float3(.62, .55, .50) * ring * .85 * (front ? 1.0 : 1.0); }
  float sg = sat(dot(d, S.sun.xyz)); b += S.sunCol.rgb * (pow(sg, 3000.0) * 30 + pow(sg, 120.0) * .16 + pow(sg, 14.0) * .008);
  if (away > .5) {                                              // the station from outside, and its end
    float3 sd = F.p1.xyz; float R = F.p1.w, bm = F.p0.y, m = dot(d, sd); float3 X = normalize(cross(sd, float3(0, 1, 0))), Y = cross(X, sd); float2 q = float2(dot(d, X), dot(d, Y)) / R; if (m < 0) q = 1e3; float r = length(q), e = fwidth(r) + .002;
    float crack = 0; float disk = smoothstep(1 + e, 1 - e, r) * (bm > .5 ? 0.0 : 1.0);
    if (disk > 0) { float z = sqrt(max(1 - r * r, 0.0)); float3 n = X * q.x + Y * q.y - sd * z, o = float3(q, z); float lat = asin(clamp(o.y, -1.0, 1.0)), lon = atan2(o.x, o.z) + .05; float2 g = float2(lon * cos(lat) * 26, lat * 26), c1 = floor(g), c2 = floor(g * 3.7), c3 = floor(g * 11); float t = .20 + .11 * h21(c1 + 90) + .09 * h21(c2 + 40) + .06 * h21(c3); float eq = smoothstep(.030, .022, abs(lat)); t *= 1 - .75 * eq;
      float bay = length(float2(lon + .42, lat - .48)) ; float cup = smoothstep(.30, .29, bay); float nl = smoothstep(-.03, .6, dot(cup > 0 ? normalize(n - .7 * (X * (o.x + .4) + Y * (o.y - .46))) : n, S.sun.xyz)); float3 pc = float3(.92, .96, 1.05) * t * (nl * 1.7 + .03); float li = step(.965, h21(floor(g * 9) + 7)) * step(.4, h21(c1)); pc += float3(1.2, .85, .45) * li * .9 * (1 - nl * .7); pc += float3(.4, .7, 1.4) * smoothstep(.05, .0, bay) * 2;
      crack = pow(sat(1 - abs(fbm(o * 5 + 2, 5) - .5) * 9), 2.0) * smoothstep(-6.0, 1.0, bm) ; pc += float3(9, 3.6, .9) * crack * smoothstep(.2, 1.0, bm + 1) + float3(6, 2.4, .6) * crack * smoothstep(-6.0, 0.0, bm) * .35; b = mix(b, pc, disk); }
    if (bm > 0) { float a = bm, ex = 1 - exp(-a * .55), n = fbm(float3(q / (1 + a * .5) * 2.2, a * .22) + fbm(float3(q * 1.4, a * .15), 4) * 1.5, 6); float br = 1.0 + 2.3 * ex, k = smoothstep(1.1, .15, r / br + (n - .5) * 1.1) * exp(-a * .28); b += blackbody(sat(k * 1.3 + .1)) * k * k * 4.6 * float3(1.1, 1, .9); b += float3(.9, .95, 1.2) * exp(-a * 3.0) * (.7 + 12 * exp(-r * 1.8)) * .5;
      float2 sq = float2(q.x * .94 + q.y * .34, (q.y * .94 - q.x * .34) * 4.2); float sr = length(sq), rr = a * 2.9; b += float3(.45, .8, 1.8) * exp(-pow((sr - rr) / (.10 + .06 * a), 2.0)) * exp(-a * .36) * 3.4 * (.6 + .8 * vnoise(float3(sq * 3, 1))); float an = atan2(q.y, q.x) / TAU * 90; float dh = h11(floor(an) + 5); b += float3(6, 3, 1) * smoothstep(.35, .0, abs(fract(an) - .5)) * step(.6, dh) * smoothstep(.10, .0, abs(r - a * (.6 + 1.4 * dh))) * exp(-a * .4); }
  }
  c += b * (1 - .9 * smoothstep(.15, .8, jump)); return c;
}
