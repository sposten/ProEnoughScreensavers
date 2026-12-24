KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float ni = F.p0.x; float3 c = k_day(d, mix(float3(.10, .12, .38), float3(.007, .013, .042), ni), mix(float3(1.2, .42, .20), float3(.030, .052, .098), ni), S.sunCol.rgb * (1 - ni), .42 * (1 - .8 * ni), F, S);
  float cv; float3 mo = k_moon(d, normalize(float3(.45, .55, -.60)), .045, float3(.95, .96, 1.05), cv); return c + ni * ((k_stars(d, 1.8, F.t) + k_milky(d) * .9) * (1 - cv) + mo);
}
