KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  if (F.p0.w > .5) return float3(.01, .008, .012); float si = F.p0.x, la = F.p0.y; float3 zen = mix(mix(float3(.16, .32, .72), float3(.022, .026, .070), si), float3(.17, .12, .38), la), hor = mix(mix(float3(.88, .76, .62), float3(.24, .11, .10), si), float3(1.15, .40, .16), la);
  float3 c = k_day(d, zen, hor, S.sunCol.rgb * (1 - .8 * si), .55 + .2 * si, F, S); if (si > .01) { float cv; float3 mo = k_moon(d, S.sun.xyz, .06, float3(.9, .92, 1.1), cv); float k = k_cloud(d, F.t, .72, .8, 5); c += si * (k_stars(d, 1.2, F.t) * (1 - cv) + mo) * (1 - .85 * k); c += si * k * float3(.16, .06, .035) * smoothstep(.5, .0, d.y); } return c;
}
