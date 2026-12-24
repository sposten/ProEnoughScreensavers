KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float ni = F.p0.x, ot = F.p0.y; float3 c = k_day(d, mix(float3(.20, .28, .62), float3(.018, .032, .095), ni), mix(float3(1.05, .55, .42), float3(.09, .14, .30), ni), S.sunCol.rgb * (1 - ni) * .8, .5, F, S);
  if (ni > .01) { float cv; float3 mo = k_moon(d, normalize(float3(-.35, .42, -.80)), .055, float3(.95, .97, 1.1), cv); c += ni * (k_stars(d, 1.3, F.t) * (1 - cv) + k_milky(d) * .35 + mo + k_aurora(F.eye.xyz, d, F.t, float3(.05, .55, .40), float3(.30, .10, .55)) * .55 * F.p0.z); }
  return mix(c, float3(.035, .016, .010), ot);
}
