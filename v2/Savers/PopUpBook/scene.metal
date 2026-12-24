static void deform(thread float3& w, thread float3& n, Vtx v, float4 a, constant Frame& F) {
  if (int(v.p.w + .1) != 4) return;                                     // the turning leaf: a sheet that bends as it is lifted
  float T = F.p0.x, th = T * PI, b = -1.25 * sin(th) * (1 - .35 * T), W = 10.4, u = w.x, up = v.n.y; float k = b / W; float t0 = clamp(th - b * .5 * (1 - T) * .6, 0.0, PI), s1 = t0 + k * u; float x, y; if (abs(k) > 1e-4) { x = (sin(s1) - sin(t0)) / k; y = (cos(t0) - cos(s1)) / k; } else { x = u * cos(t0); y = u * sin(t0); }
  w = float3(x, max(y, .0) + .03, w.z); n = float3(-sin(s1), cos(s1), 0) * (up > 0 ? 1 : -1); w += n * .014;
}
static float fiber(float2 p) { return vnoise(float3(p * float2(60, 9), 1)) * .4 + vnoise(float3(p * float2(11, 70), 5)) * .35 + vnoise(float3(p * 34, 9)) * .25; }
static float3 page(int id, float2 p) {                                  // the printed spread under each world
  float n = fbm(float3(p * .7, id * 7), 5), n2 = fbm(float3(p * 2.3, id * 3 + 1), 4); float3 c;
  if (id == 0) { c = mix(float3(.36, .52, .33), float3(.55, .64, .38), n); float d = abs(p.y - 4.2 * sin(p.x * .22) * .3 + 1.1); c = mix(c, float3(.88, .78, .58), smoothstep(1.0 + .3 * n2, .75, abs(p.x - .9 * sin(p.y * .5)) * (p.y > -2.4 ? 1.0 : 9.0))); c = mix(c, mix(float3(.24, .48, .74), float3(.44, .68, .86), n2), smoothstep(.75, .6, d) * step(1.1, abs(p.x))); }
  else if (id == 1) { float w = sin(p.y * 7 + 1.4 * sin(p.x * .9) + n * 5); c = mix(float3(.10, .36, .62), float3(.22, .54, .76), n) * (1 + .10 * smoothstep(.75, .9, w)); }
  else if (id == 2) { c = mix(float3(.035, .055, .16), float3(.12, .10, .30), n); c += float3(.20, .16, .32) * pow(n2, 3.0) * 1.6; float2 q = p * 5, i = floor(q); c += float3(.85, .78, .55) * step(.965, h21(i)) * smoothstep(.22, .10, length(fract(q) - .5)); }
  else if (id == 3) { c = mix(float3(.10, .17, .26), float3(.16, .27, .33), n) * (.8 + .4 * n2); c = mix(c, float3(.42, .47, .50), .55 * smoothstep(1.3, .5, abs(p.x - 1.2 * sin(p.y * .45) + n - .5))); }
  else { c = mix(float3(.80, .66, .44), float3(.90, .78, .56), n); float2 q = p + float2(-1.4, -1.4); float r = length(q); c = mix(c, float3(.92, .88, .78), smoothstep(.06, .0, abs(r - 2.8) - .10)); c = mix(c, float3(.36, .52, .74), .55 * step(.5, fract(atan2(q.y, q.x) / TAU * 24)) * smoothstep(3.6, 3.55, r) * smoothstep(3.0, 3.05, r)); c = mix(c, float3(.50, .60, .40), smoothstep(6.6, 8.0, abs(p.x) + n)); }
  float2 e = float2(10.4, 6.65) - abs(p); float b = min(min(e.x, e.y), abs(p.x)); float3 cream = float3(.93, .87, .74) * (.95 + .08 * n); float bd = smoothstep(.36, .40, b); c = mix(cream, c, bd); c = mix(c, float3(.70, .46, .14), smoothstep(.03, .015, abs(b - .24))); return c;
}
static float3 paper(float3 w, float3 n, float3 v, float3 a, float2 u, float thin, float2 px, constant StageU& S, ShTex sh) {
  float f = fiber(u); a *= .90 + .17 * f; float e = .012; float3 g = float3(fiber(u + float2(e, 0)) - f, fiber(u + float2(0, e)) - f, 0) / e; n = bump(n, g * .0035); float s = shadow(w, dot(n, S.sun.xyz) > 0 ? n : -n, px, S, sh);
  float3 c = a * (S.sunCol.rgb * sat(dot(n, S.sun.xyz)) * s + amb(n, S)) + lamps(w, n, v, .95, .01, a, S); c += a * a * S.sunCol.rgb * s * sat(-dot(n, S.sun.xyz)) * .30 * thin; c += a * a * lamps(w, -n, v, 1, 0, float3(.34), S) * thin; return c + S.sunCol.rgb * s * .012 * pow(sat(dot(n, normalize(v + S.sun.xyz))), 12.0);
}
static float3 material(SV in, float3 n, float3 v, float dist, constant Frame& F, constant StageU& S, ShTex sh, texture2d<float> mir) {
  int m = int(in.mat + .1); float3 w = in.w; if (m == 5) in.c.rgb *= .62; float3 a = in.c.rgb; bool edge = fract(in.mat + .01) > .3;
  if (m == 5) return a * (edge ? .5 : 1.0) * (.88 + .12 * fiber(in.o.xy)) * .85;
  if (m == 1) { if (edge) return paper(w, n, v, float3(.94, .91, .85), in.o.xy, .6, in.pos.xy, S, sh); float wc = fbm(float3(in.o.xy * .9, in.ex * 40), 4), wd = fbm(float3(in.o.xy * 3.1, in.ex * 11), 3); a *= .80 + .34 * wc + .12 * (wd - .5); return paper(w, n, v, a, in.o.xy * .8 + in.ex * 9, 1, in.pos.xy, S, sh); }
  if (m == 2) { int id = int(w.x > 0 ? F.p0.y : F.p0.z); float gut = 1 - .55 * exp(-abs(w.x) * 2.2); return paper(w, n, v, page(id, w.xz) * gut, w.xz * .8, 0, in.pos.xy, S, sh); }
  if (m == 4) { bool front = in.o.y > -.0005; float2 p = front ? float2(in.o.x, in.o.z) : float2(-in.o.x, in.o.z); return paper(w, n, v, page(int(front ? F.p0.z : F.p0.y), p), p * .8, .6, in.pos.xy, S, sh); }
  if (m == 3) { float2 p = w.xz * float2(.12, 1.0); float pl = floor(w.z / 5.2); p.x += h11(pl + 40) * 9; float r = fbm(float3(p.x * 1.2, p.y * 1.5, pl), 5), gr = fbm(float3(p.x * 3, w.z * 9, pl), 4); a *= .55 + .85 * r + .45 * (gr - .5); a *= .82 + .18 * smoothstep(.0, .06, abs(fract(w.z / 5.2) - .5) * -1 + .5); return lit(w, normalize(n + float3(0, 0, (gr - .5) * .08)), v, a, .34, .045, 1, in.pos.xy, S, sh); }
  if (m == 7) { float l = abs(n.y) < .5 ? .72 + .28 * vnoise(float3(w.y * 90, w.x * .3, w.z * .3)) : 1; return lit(w, n, v, a * l, .95, .01, 1, in.pos.xy, S, sh); }
  return lit(w, n, v, a * (.85 + .2 * vnoise(w * 9)), .4, .06, 1, in.pos.xy, S, sh);
}
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {   // a dim study: soft lamps far out of focus
  float3 c = mix(float3(.020, .016, .018), float3(.045, .035, .035), sat(d.y * .8 + .3)); float az = atan2(d.x, -d.z), el = asin(clamp(d.y, -1.0, 1.0));
  for (int i = 0; i < 26; i++) { float a = (h11(i * 1.7 + 3) - .5) * 3.0, e = .02 + .55 * h11(i * 2.3 + 9), r = .035 + .045 * h11(i * 3.1); float q = length(float2(az - a, el - e)); float3 k = i % 3 == 0 ? float3(.22, .34, .62) : float3(.90, .48, .17); c += k * (smoothstep(r, r * .86, q) * (.10 + .10 * smoothstep(r * .6, r, q))) * (.4 + .8 * h11(i * 5.3)) * (.85 + .15 * sin(F.t * .4 + i)); } return c;
}
