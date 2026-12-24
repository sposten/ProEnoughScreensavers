KIT_SCENE
// Night over the city, and the galaxy that is watching
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float3 c = k_day(d, float3(.012, .010, .045), float3(.16, .06, .20), S.sunCol.rgb * .3, .45, F, S); float k = k_cloud(d, F.t, .35, .8, 5);
  return c + (k_stars(d, 1.6, F.t) + 2.2 * k_milky(d)) * (1 - .8 * k) * F.p0.x;
}
