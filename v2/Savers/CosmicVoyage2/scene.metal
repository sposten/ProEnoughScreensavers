KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  if (F.p0.x < .5) { float3 c = k_day(d, float3(.07, .10, .27), float3(.86, .36, .20), float3(1.6, .75, .32), .42, F, S); return c + k_stars(d, .5, F.t) * smoothstep(.25, .7, d.y); }
  float3 c = k_stars(d, 2.2, F.t) + k_milky(d) * 1.3; float n = fbm(d * 2.2 + 3, 6), m = fbm(d * 3.4 - 5, 5); c += (smoothstep(.45, .8, n) * float3(.10, .035, .16) + smoothstep(.5, .8, m) * float3(.02, .09, .15)) * 1.2; float su = max(0., dot(d, S.sun.xyz)); return c + float3(1, .92, .8) * (pow(su, 1800.) * 30 + pow(su, 60.) * .25);
}
