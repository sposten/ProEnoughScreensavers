constant float KZ = TAU / 1620.0;
static float pathx(float z) { return 15 * sin(z * KZ * 3) + 6.5 * sin(z * KZ * 8 + 1); }
static float gh(float2 p) { float c = p.x - pathx(p.y); return 7.5 * (1 - exp(-c * c / 700)) + 1.1 * sin(p.y * KZ * 11 + p.x * .05) + .42 * sin(p.x * .23 + p.y * KZ * 45) + .2 * sin(p.y * KZ * 101 - p.x * .31); }
static void deform(thread float3& w, thread float3& n, Vtx v, float4 a, constant Frame& F) {
  if (v.p.w == 4) { w.y = gh(w.xz); float e = .3; n = normalize(float3(gh(w.xz - float2(e, 0)) - gh(w.xz + float2(e, 0)), 2 * e, gh(w.xz - float2(0, e)) - gh(w.xz + float2(0, e)))); }
  else if (v.p.w == 2) { float k = v.n.w * v.n.w; w += float3(sin(F.t * 1.1 + w.x * .3 + a.x * 9), .5 * sin(F.t * 1.7 + w.z * .4 + a.x * 20), cos(F.t * .9 + w.z * .3)) * .16 * k; }
  else if (v.p.w == 5) { float f = sin(F.t * (7 + 2 * a.x) + a.x * 30); w.y += v.n.w * v.n.w * f * .55; }
}
static float bark(float3 p) { return vnoise(p * float3(5.5, .42, 5.5)) * .6 + vnoise(p * float3(13, 1.1, 13) + 7) * .28 + vnoise(p * float3(31, 5, 31)) * .12; }
static float moss(float3 p) { return vnoise(p * 9) * .5 + vnoise(p * 23) * .3 + vnoise(p * 60) * .2; }
static float3 material(SV in, float3 n, float3 v, float dist, constant Frame& F, constant StageU& S, ShTex sh, texture2d<float> mir) {
  int m = int(in.mat + .1); float3 w = in.w, a; float fade = sat(1.3 - dist / 60); w.z = fmod(w.z, 1620.0);
  if (m == 1 || m == 3) {
    float3 p = w; if (m == 3) p = float3(in.o.x * 1.2, in.o.z, in.o.y * 1.2); float h = bark(p), e = .02; float3 g = float3(bark(p + float3(e, 0, 0)) - h, bark(p + float3(0, e, 0)) - h, bark(p + float3(0, 0, e)) - h) / e; if (m == 3) g = g.xzy; n = bump(n, g * .075 * fade);
    float crev = smoothstep(.28, .62, h); a = in.c.rgb * mix(.22, 1.35, crev) * (.8 + .5 * vnoise(w * .35)); a = mix(a, float3(.24, .20, .17), .35 * smoothstep(.5, .8, vnoise(w * float3(1.2, .15, 1.2) + 5)));
    float mo = m == 3 ? smoothstep(-.1, .55, n.y + .7 * (fbm(w * .9, 3) - .5)) : smoothstep(5.5, .0, in.o.y + 3.5 * (fbm(w * 1.1, 3) - .5) * 2) * .55 * smoothstep(-.4, .7, n.x); float mm = moss(w); a = mix(a, float3(.105, .165, .030) * (.5 + 1.1 * mm), mo);
    if (m == 1) { float an = atan2(in.o.z, in.o.x), hole = abs(an - .6) * 2.2 + in.o.y * .16; float cave = in.a.x > .62 && in.a.y > 1.4 ? smoothstep(.62, .45, hole + .15 * vnoise(w * 3)) : 0; a *= 1 - .97 * cave; }
    float ao = m == 3 ? .6 + .4 * sat(n.y + .5) : .55 + .45 * smoothstep(0.0, 6.0, in.o.y); return lit(in.w, n, v, a, .85, .025, ao * mix(.6, 1.0, crev), in.pos.xy, S, sh);
  }
  if (m == 2) {
    if (dot(n, v) < 0) n = -n; a = in.c.rgb * (.75 + .5 * in.a.x); float s = shadow(in.w, S.sun.xyz, in.pos.xy, S, sh); float bk = sat(dot(-n, S.sun.xyz)) + .35, vs = pow(sat(dot(-v, S.sun.xyz)), 5.0);
    float3 c = a * (S.sunCol.rgb * sat(dot(n, S.sun.xyz)) * s + amb(n, S) * .85); c += a * float3(1.35, 1.25, .45) * S.sunCol.rgb * s * bk * (.26 + 1.1 * vs); c += S.sunCol.rgb * s * .05 * pow(sat(dot(n, normalize(v + S.sun.xyz))), 24.0) + lamps(in.w, n, v, .7, .02, a, S); return c;
  }
  if (m == 5) return in.c.rgb * amb(n, S) + S.sunCol.rgb * .01;
  // forest floor: needles, trail, moss, scattered twigs
  float c0 = w.x - pathx(in.w.z), tr = smoothstep(2.6, .9, abs(c0) + 1.1 * (fbm(float3(w.xz * .6, 1), 3) - .5)); float l1 = fbm(float3(w.xz * 1.1, 3), 4), nd = 0; for (int i = 0; i < 3; i++) { float2 q = rot(i * 1.05 + .3) * w.xz * float2(26, 5.5); nd = max(nd, vnoise(float3(q, i * 5)) * (.7 + .3 * h21(floor(q)))); }
  a = mix(float3(.115, .058, .030), float3(.235, .120, .058), nd) * (.55 + .8 * l1); a = mix(a, float3(.26, .165, .095) * (.7 + .5 * nd), tr * .75); float mo = smoothstep(.52, .70, fbm(float3(w.xz * .33, 9), 4)) * (1 - tr); a = mix(a, float3(.085, .14, .030) * (.5 + moss(w)), mo * .85);
  float e = .05; float hh = vnoise(float3(w.xz * 7, 2)), hx = vnoise(float3((w.xz + float2(e, 0)) * 7, 2)), hz = vnoise(float3((w.xz + float2(0, e)) * 7, 2)); n = bump(n, float3(hx - hh, 0, hz - hh) / e * .035 * fade); return lit(in.w, n, v, a, .9, .02, .75, in.pos.xy, S, sh);
}
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float y = max(d.y, 0.0); float3 c = mix(S.skyH.rgb, S.skyT.rgb, pow(y, .5)) * 1.15; float sd = sat(dot(d, S.sun.xyz)), dusk = S.sunCol.w; c = mix(S.fogCol.rgb, c, smoothstep(-.06, .16, d.y));
  float2 p = d.xz / (y + .12); float cl = smoothstep(.46, .82, fbm(float3(p * float2(.55, 1.3) + F.t * .01, 2) + fbm(float3(p * 1.7, 5), 4) * .6, 6)) * smoothstep(.0, .22, d.y); float3 cc = mix(S.skyH.rgb * 1.1, S.sunCol.rgb * .24, .3 + .7 * pow(sd, 3.0)); c = mix(c, cc, cl * .7 * (1 - .5 * dusk));
  c += S.sunCol.rgb * (pow(sd, 1800.0) * 16 * (1 - dusk) + pow(sd, 90.0) * .22 + pow(sd, 9.0) * .035); if (dusk > .01) { float3 q = d * 220, i = floor(q); float h = h31(i); c += dusk * step(.992, h) * smoothstep(.3, .0, length(fract(q) - .5)) * float3(1, 1.1, 1.4) * 1.2 * smoothstep(0.0, .3, d.y); } return c;
}
