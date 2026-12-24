KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float ni = F.p0.x, su = F.p0.y; float3 c = k_day(d, mix(mix(float3(.16, .32, .68), float3(.20, .18, .42), su), float3(.010, .014, .045), ni), mix(mix(float3(1.0, .78, .50), float3(1.3, .50, .18), su), float3(.10, .06, .07), ni), S.sunCol.rgb * pow(1 - ni, 6.0), .52 - .2 * ni, F, S);
  if (ni > .01) { float cv; float3 mo = k_moon(d, S.sun.xyz, .13, float3(1.25, .72, .30), cv); c += ni * ((k_stars(d, 1.3, F.t) + k_milky(d) * .4) * (1 - cv) + mo); } return c;
}
