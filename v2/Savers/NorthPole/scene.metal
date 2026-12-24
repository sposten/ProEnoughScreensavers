static void deform(thread float3& w, thread float3& n, Vtx v, float4 a, constant Frame& F) {}
static float3 snowc(float3 w, float3 n, float3 v, float dist, float2 px, constant StageU& S, ShTex sh, float ao) {
  float e = .06, fd = sat(1.2 - dist / 45); float h = vnoise(w * float3(1.7, 1.7, 1.7)) * .6 + vnoise(w * 6) * .2; float3 g = float3(vnoise((w + float3(e, 0, 0)) * 1.7) * .6 + vnoise((w + float3(e, 0, 0)) * 6) * .2 - h, 0, vnoise((w + float3(0, 0, e)) * 1.7) * .6 + vnoise((w + float3(0, 0, e)) * 6) * .2 - h) / e; n = bump(n, g * .16 * fd);
  float3 c = lit(w, n, v, float3(.80, .85, .93), .75, .03, ao, px, S, sh); float3 q0 = w * 38, q = floor(q0), r = normalize(h33(fmod(abs(q), 517.0)) - .5); float gl = pow(sat(dot(r, normalize(v + S.sun.xyz))), 60.0) * step(.7, h31(fmod(abs(q), 391.0))) * smoothstep(.42, .12, length(fract(q0) - .5)); c += gl * (S.sunCol.rgb * 5 + float3(.3)) * sat(1 - dist / 16); c += float3(.03, .06, .12) * pow(1 - sat(dot(n, v)), 3.0); return c;
}
static float3 material(SV in, float3 n, float3 v, float dist, constant Frame& F, constant StageU& S, ShTex sh, texture2d<float> mir) {
  int m = int(in.mat + .1); float3 w = in.w, a = in.c.rgb;
  if (m == 1 || m == 4) return snowc(w, n, v, dist, in.pos.xy, S, sh, 1);
  if (m == 2) {                                                     // the ice: black glass with skate marks, cracks and drifted snow
    float r = length(w.xz); float2 p = w.xz; float sn = smoothstep(.52, .72, fbm(float3(p * .16, 2), 5)) * .8; float cr = 0; for (int i = 0; i < 3; i++) { float k = .10 * pow(2.1, i); float f = fbm(float3(p * k + i * 9, 1), 4); cr += smoothstep(.012, .0, abs(f - .5)) / (1.4 + i * 1.6); }
    float sk = 0; for (int i = 0; i < 9; i++) { float2 c = (h22(float2(i, 3)) - .5) * 26; float R = 9 + 22 * h11(i * 3.1); sk += smoothstep(.03 + dist * .0012, .0, abs(length(p - c) - R)) * smoothstep(.35, .6, vnoise(float3(p * .5, i))) * .5; } float mk = sat(cr * .55 + sk * .45) * sat(1.2 - dist / 60);
    float2 g = float2(vnoise(float3(p * 1.3, 1)) - .5, vnoise(float3(p * 1.3, 7)) - .5) * .020 + (float2(vnoise(float3(p * 11, 1)), vnoise(float3(p * 11, 7))) - .5) * .006; float2 uv = in.pos.xy / F.res + g; float3 rf = mir.sample(s_lin, uv).rgb * .4; for (int i = 0; i < 6; i++) { float an = i * 1.047 + ign(in.pos.xy, F.t) * 1.05; rf += .1 * mir.sample(s_lin, uv + float2(cos(an), sin(an)) * float2(.0022, .006)).rgb; }
    float fr = .10 + .90 * pow(1 - sat(v.y), 3.2); float3 ice = float3(.012, .040, .070) * (amb(float3(0, 1, 0), S) * 5 + .4) + lamps(w, float3(0, 1, 0), v, .12, .10, float3(.05, .10, .15), S); float3 c = mix(ice, rf, fr * .92) + float3(.35, .5, .7) * mk * (amb(float3(0, 1, 0), S) + .05) * 1.3; (void)r; return mix(c, snowc(w, float3(0, 1, 0), v, dist, in.pos.xy, S, sh, 1), sn * .75);
  }
  if (m == 5) { float f = .75 + .25 * vnoise(float3(w * .8 + F.t * .25)); float2 q = in.o.xy; (void)q; return a * f * (.55 + .6 * h31(floor(in.w * .23) + 4)); }
  if (m == 6) return a * .75;
  if (m == 11) { float3 q = n; q.xz = rot(F.t * .35) * q.xz; float lat = abs(fract(asin(clamp(q.y, -1.0, 1.0)) / PI * 9) - .5), lon = abs(fract(atan2(q.z, q.x) / TAU * 14) - .5); float ln = smoothstep(.44, .49, max(lat, lon)); float ld = smoothstep(.5, .56, fbm(q * 2.2 + 3, 5)); return a * (.14 + .5 * ld + .6 * ln) + float3(.6, 1, 1.6) * pow(1 - sat(dot(n, v)), 3.0) * 1.5; }
  if (m == 10) { float s = fract(atan2(in.o.z, in.o.x) / TAU + in.o.y * .34); float e = fwidth(s) * 1.2 + .004; float k = smoothstep(.25 - e, .25 + e, abs(s - .5)); a = mix(float3(.60, .035, .030), float3(.88, .89, .92), k); return lit(w, n, v, a, .18, .10, 1, in.pos.xy, S, sh); }
  if (m == 8) { float sn = smoothstep(.25, .62, n.y + .55 * (vnoise(w * 2.3) - .5)); if (in.o.y > 1.0 && length(w.xz) < 9) sn *= .30 * smoothstep(.45, .6, vnoise(w * 1.7)); float3 c = lit(w, normalize(n + (h33(floor(w * 14)) - .5) * .5), v, a * (.6 + .8 * vnoise(w * 5)), .9, .02, .9, in.pos.xy, S, sh); return sn > .01 ? mix(c, snowc(w, n, v, dist, in.pos.xy, S, sh, .9), sn * .92) : c; }
  if (m == 3) { float pl = in.o.y * 4.2; float g = smoothstep(.10, .0, abs(fract(pl) - .5) - .42) ; a *= (.62 + .5 * vnoise(float3(in.o.x * 1.4 + in.o.z * 1.4, floor(pl) * 3.7, 1)) + .15 * vnoise(in.o * float3(3, 30, 3))) * mix(.5, 1.0, g); return lit(w, n, v, a, .8, .02, .9, in.pos.xy, S, sh) + a * float3(.10, .05, .02); }
  return lit(w, n, v, a, m == 9 ? .22 : .8, m == 9 ? .14 : .02, 1, in.pos.xy, S, sh);
}
static float3 aurora(float3 d, float t, float j, float k) {          // folded curtains, marched through their height
  float3 c = 0; if (d.y < .03) return c; float2 pv = 0;
  for (int i = 0; i < 26; i++) {
    float h = (i + j) / 26, y = 1 + h * 1.35; float2 p = d.xz / (d.y + .14) * y * .62; p += float2(t * .012, 3); float2 q = p; float w = 0, am = 1; for (int o = 0; o < 3; o++) { q += am * .55 * float2(sin(q.y * 1.7 + t * .10 + o), cos(q.x * 1.3 - t * .08 + o * 2)); am *= .6; } (void)w; (void)pv;
    float r = abs(sin(q.x * 1.25 + .7 * sin(q.y * .9))); float band = pow(1 - r, 9.0) * (.35 + .65 * vnoise(float3(q * 7.5, t * .25))) * smoothstep(.25, .6, vnoise(float3(p * .55, t * .03))); float fall = exp(-h * 3.0) * smoothstep(0.0, .06, h);
    float3 col = mix(float3(.10, .95, .85), float3(.20, .38, 1.5), smoothstep(.05, .45, h)); col = mix(col, float3(.75, .22, 1.35), smoothstep(.4, .95, h)); c += col * band * fall;
  } return c * k * .62 * smoothstep(.03, .22, d.y);
}
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float y = max(d.y, 0.0); float3 c = mix(float3(.050, .085, .175), float3(.006, .013, .042), pow(y, .55)); c += float3(.10, .06, .05) * exp(-y * 9) * pow(sat(dot(normalize(d.xz + 1e-5), normalize(float2(.4, -.9))) * .5 + .5), 2.0);
  float3 q = d * 210, i = floor(q); float h = h31(i); c += step(.985, h) * smoothstep(.30, .0, length(fract(q) - .5)) * (.3 + 3 * pow(fract(h * 771.0), 2.0)) * float3(.85, .95, 1.25) * smoothstep(.02, .2, d.y); float mw = exp(-pow(dot(d, normalize(float3(.7, .4, .5))) * 4.0, 2.0)); c += mw * float3(.055, .06, .10) * pow(fbm(d * 7, 5), 2.0) * 2.4;
  c += aurora(d, F.t, fract(h21(floor(d.xz * 900) + floor(d.y * 900))), F.p0.x);
  float sd = dot(d, S.sun.xyz); c += float3(1.25, 1.3, 1.4) * smoothstep(.99955, .99966, sd) * (.6 + .6 * fbm(d * 55, 4)) + float3(.10, .15, .28) * (pow(sat(sd), 500.0) * 2 + pow(sat(sd), 24.0) * .35);
  // far mountains
  float az = atan2(d.z, d.x); float3 mp = float3(cos(az), sin(az), 0) * 3.4; float r1 = .055 + .11 * fbm(mp + 3, 6), r2 = .02 + .10 * fbm(mp * 1.7 + 11, 6); if (d.y < r1) { float s = fbm(float3(mp.xy * 9, d.y * 40), 4); c = mix(float3(.055, .085, .16), float3(.10, .15, .27), s) * smoothstep(-.05, .16, d.y) + float3(.035, .055, .11) * .7; } if (d.y < r2) { float s = fbm(float3(mp.xy * 14, d.y * 60), 4); c = mix(float3(.045, .072, .14), float3(.085, .13, .24), s) * .85; } return c;
}
